defmodule Flipper.Descriptions do
  @moduledoc """
  Canned descriptions, and the one each draft is given: by Claude, or by a person.
  """

  import Ecto.Query

  alias Flipper.Ai
  alias Flipper.Descriptions.CannedDescription
  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Photo
  alias Flipper.Drafts.Snapshot
  alias Flipper.Repo
  alias Flipper.Workers.ChooseDescription

  # A draft's description can change until its photo pick.
  @open ~w(photos_taken photo_edits_drafted)

  @choose_prompt """
  You help list second-hand items on eBay. From the item's title, condition, and photo, \
  choose the canned description that fits the item best. If no other description fits, choose New item.\
  """

  def list_canned, do: Repo.all(from c in CannedDescription, order_by: c.title)

  def get_canned!(id), do: Repo.get!(CannedDescription, id)

  def create_canned(attrs) do
    %CannedDescription{}
    |> CannedDescription.changeset(attrs)
    |> Repo.insert()
  end

  def update_canned(%CannedDescription{} = canned, attrs) do
    canned
    |> CannedDescription.changeset(attrs)
    |> Repo.update()
  end

  def delete_canned(%CannedDescription{} = canned), do: Repo.delete(canned)

  def change_canned(%CannedDescription{} = canned, attrs \\ %{}) do
    CannedDescription.changeset(canned, attrs)
  end

  @doc """
  Builds the draft's description. Personalization changes only this function and its job.
  """
  def compose(%Draft{canned_description: %CannedDescription{body: body}}), do: body

  @doc """
  The description as eBay HTML: escaped, a paragraph per blank-line-separated block.
  """
  def html(text) when is_binary(text) do
    text
    |> String.replace("\r\n", "\n")
    |> String.trim()
    |> String.split(~r/\n\s*\n/)
    |> Enum.map_join(fn paragraph ->
      lines = paragraph |> String.split("\n") |> Enum.map_join("<br>", &escape/1)
      "<p>" <> lines <> "</p>"
    end)
  end

  @doc """
  Queues Claude's choice for the draft.
  """
  def enqueue(%Draft{id: id}), do: Oban.insert(ChooseDescription.new(%{draft_id: id}))

  @doc """
  Asks Claude to choose the draft's canned description. A person's pick stays.
  """
  def choose(draft_id) do
    draft = Repo.get!(Draft, draft_id)

    if chosen?(draft) do
      :ok
    else
      with {:ok, path, type} <- first_photo(draft_id),
           {:ok, canned} <- canned_by_title(),
           {:ok, title} <- Ai.choose(@choose_prompt, facts(draft), {path, type}, Map.keys(canned)) do
        save_choice(draft_id, canned[title])
      end
    end
  end

  @doc """
  Saves a person's pick of canned description, until the photo pick.
  """
  def pick(%Draft{id: id}, canned_id) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: state} = draft when state in @open <- lock(id),
             %CannedDescription{} = canned <- Repo.get(CannedDescription, canned_id),
             {:ok, draft} <-
               change_draft(draft, canned_description_id: canned.id, description_error: nil) do
          draft
        else
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:invalid_transition)
        end
      end)

    with {:ok, draft} <- result do
      Drafts.broadcast_changed(id)
      {:ok, draft}
    end
  end

  def record_error(draft_id, reason) when is_binary(reason) do
    {1, _} =
      Repo.update_all(from(d in Draft, where: d.id == ^draft_id),
        set: [description_error: reason]
      )

    Drafts.broadcast_changed(draft_id)
    :ok
  end

  @doc """
  Clears a failed choice and asks Claude again.
  """
  def retry(%Draft{id: id}) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: state, description_error: error} = draft
             when state in @open and is_binary(error) <- lock(id),
             {:ok, draft} <- change_draft(draft, description_error: nil),
             {:ok, %Oban.Job{conflict?: false}} <- enqueue(draft) do
          draft
        else
          {:ok, %Oban.Job{conflict?: true}} -> Repo.rollback(:job_already_queued)
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:nothing_to_retry)
        end
      end)

    with {:ok, draft} <- result do
      Drafts.broadcast_changed(id)
      {:ok, draft}
    end
  end

  defp save_choice(draft_id, %CannedDescription{id: canned_id}) do
    {:ok, saved?} =
      Repo.transaction(fn ->
        draft = lock(draft_id)

        if draft.state in @open and not chosen?(draft) do
          {:ok, _draft} =
            change_draft(draft, canned_description_id: canned_id, description_error: nil)

          true
        else
          false
        end
      end)

    if saved?, do: Drafts.broadcast_changed(draft_id)
    :ok
  end

  defp chosen?(%Draft{canned_description_id: id}), do: not is_nil(id)

  defp facts(draft) do
    [{"Title", draft.title}, {"Condition", condition(draft)}]
    |> Enum.reject(fn {_label, value} -> is_nil(value) end)
  end

  # The label of the condition eBay shows as selected, such as New or Pre-owned.
  defp condition(%Draft{id: id}) do
    with %Snapshot{modules: %{"CONDITION" => module}} <- Repo.get_by(Snapshot, draft_id: id),
         %{"value" => value, "options" => options} <- condition_field(module),
         %{"label" => %{"textSpans" => [%{"text" => text} | _]}} <-
           Enum.find(options, &(&1["value"] == value)) do
      String.trim(text)
    else
      _ -> nil
    end
  end

  defp condition_field(module) do
    Enum.find_value(module, fn
      {_key, %{"name" => "condition"} = field} -> field
      _ -> nil
    end)
  end

  defp first_photo(draft_id) do
    photo =
      Repo.one(from p in Photo, where: p.draft_id == ^draft_id, order_by: p.position, limit: 1)

    case photo && Drafts.photo_file(photo) do
      {:ok, path, type} -> {:ok, path, type}
      _ -> {:error, "the first photo is missing"}
    end
  end

  defp canned_by_title do
    case list_canned() do
      [] -> {:error, "there are no canned descriptions"}
      canned -> {:ok, Map.new(canned, &{&1.title, &1})}
    end
  end

  defp lock(id), do: Repo.one!(from d in Draft, where: d.id == ^id, lock: "FOR UPDATE")

  defp change_draft(draft, changes) do
    draft
    |> Ecto.Changeset.change(changes)
    |> Repo.update()
  end

  defp escape(line) do
    line |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
  end
end
