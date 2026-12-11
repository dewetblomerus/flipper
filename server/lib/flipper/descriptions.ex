defmodule Flipper.Descriptions do
  @moduledoc """
  Canned descriptions, the one each draft is given (by Claude, or by a person), and Claude's
  personalization of it.
  """

  import Ecto.Query

  alias Flipper.Ai
  alias Flipper.Descriptions.CannedDescription
  alias Flipper.Descriptions.Facts
  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Photo
  alias Flipper.Repo
  alias Flipper.Workers.ChooseDescription
  alias Flipper.Workers.PersonalizeDescription

  # A draft's description can change until its photo pick.
  @open ~w(photos_taken photo_edits_drafted)

  @choose_prompt """
  You help list second-hand items on eBay. From the item's title, condition, and photo, \
  choose the canned description that fits the item best. If no other description fits, choose New!.\
  """

  @personalize_prompt """
  Your job is NOT simply to describe the item in the photograph. Your job is to think like an experienced reseller who understands vintage aesthetics, current design trends, collector interests, buyer search behavior, and the language people use when shopping.

  Analyze each item and identify the most marketable aesthetic, style, era, and niche audience. Think beyond the obvious physical description.

  I want you to approach every item from these angles:

  1. Identify the Aesthetic Look for recognizable design movements, styles, eras, and aesthetics.  Identify the styles that genuinely fit the item. Don't force an aesthetic just because it's trending.

  2. Think Like a Buyer
  Identify the different types of buyers who might want this item and what they would search for.

  3. Generate High-Value Search Keywords Prioritize terms with actual search relevance, not just creative-sounding adjectives.

  4. Use those keywords to write 1-2 sentences that will help the right buyer find this item. Avoid repeating the canned description. Focus on what makes this item unique and appealing to collectors or enthusiasts,
  do not describe the details of the item, just focus on using the keywords.

  Some things to consider:

  Choose what is most relevant to selling each item.

  Most importantly: Think like a reseller trying to find the RIGHT BUYER, not an AI trying to describe a photograph.

  For every item, ask yourself: What would someone who specifically loves this style, era, or aesthetic type into the eBay search bar?

  DO NOT DESCRIBE THE ITEM. THE USERS CAN SEE THE ITEM. Instead, focus on the keywords that will help the right buyer find it and.

  Write plain text, with no \
  HTML, markdown, or emoji.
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
  Builds the draft's description: the canned body, then Claude's personalization. Only this
  function joins them.
  """
  def compose(%Draft{personalization: text, canned_description: %CannedDescription{body: body}})
      when is_binary(text),
      do: body <> "\n\n" <> text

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
  The draft fields that clear when every AI step starts again.
  """
  def cleared do
    [
      canned_description_id: nil,
      description_error: nil,
      personalization: nil,
      personalization_error: nil
    ]
  end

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
           {:ok, title} <-
             Ai.choose(@choose_prompt, Facts.choose(draft), {path, type}, Map.keys(canned)) do
        save_choice(draft_id, canned[title])
      end
    end
  end

  @doc """
  Asks Claude to personalize the canned description. A result for a description the draft no
  longer has is dropped.
  """
  def personalize(draft_id, canned_id) do
    draft = Draft |> Repo.get!(draft_id) |> Repo.preload(:canned_description)

    if due?(draft, canned_id) do
      canned = draft.canned_description
      facts = Facts.personalize(draft) ++ [{"Canned description", canned.body}]

      with {:ok, path, type} <- first_photo(draft_id),
           {:ok, text} <- Ai.personalize(personalize_prompt(canned), facts, {path, type}) do
        save_personalization(draft_id, canned_id, text)
      end
    else
      :ok
    end
  end

  @doc """
  Saves a person's pick of canned description, until the photo pick, and personalizes it.
  """
  def pick(%Draft{id: id}, canned_id) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: state} = draft when state in @open <- lock(id),
             %CannedDescription{} = canned <- Repo.get(CannedDescription, canned_id),
             {:ok, draft} <- set_canned(draft, canned.id) do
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

  def record_personalization_error(draft_id, canned_id, reason) when is_binary(reason) do
    Repo.update_all(
      from(d in Draft, where: d.id == ^draft_id and d.canned_description_id == ^canned_id),
      set: [personalization_error: reason]
    )

    Drafts.broadcast_changed(draft_id)
    :ok
  end

  @doc """
  Clears the failed choice or personalization, and asks Claude again.
  """
  def retry(%Draft{id: id}) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: state} = draft when state in @open <- lock(id),
             {:ok, changes, job} <- retry_step(draft),
             {:ok, draft} <- change_draft(draft, changes),
             {:ok, %Oban.Job{conflict?: false}} <- Oban.insert(job) do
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

  defp retry_step(%Draft{description_error: error} = draft) when is_binary(error) do
    {:ok, [description_error: nil], ChooseDescription.new(%{draft_id: draft.id})}
  end

  defp retry_step(%Draft{personalization_error: error, canned_description_id: canned_id} = draft)
       when is_binary(error) and not is_nil(canned_id) do
    {:ok, [personalization_error: nil], personalize_job(draft.id, canned_id)}
  end

  defp retry_step(_draft), do: :nothing_to_retry

  defp save_choice(draft_id, %CannedDescription{id: canned_id}) do
    {:ok, saved?} =
      Repo.transaction(fn ->
        draft = lock(draft_id)

        if draft.state in @open and not chosen?(draft) do
          {:ok, _draft} = set_canned(draft, canned_id)
          true
        else
          false
        end
      end)

    if saved?, do: Drafts.broadcast_changed(draft_id)
    :ok
  end

  # A new description needs its own personalization.
  defp set_canned(draft, canned_id) do
    changes = Keyword.put(cleared(), :canned_description_id, canned_id)

    with {:ok, draft} <- change_draft(draft, changes),
         {:ok, _job} <- Oban.insert(personalize_job(draft.id, canned_id)) do
      {:ok, draft}
    end
  end

  defp save_personalization(draft_id, canned_id, text) do
    {:ok, saved?} =
      Repo.transaction(fn ->
        draft = lock(draft_id)

        if draft.state in @open and due?(draft, canned_id) do
          {:ok, _draft} = change_draft(draft, personalization: text, personalization_error: nil)
          true
        else
          false
        end
      end)

    if saved? do
      :ok = Drafts.advance(draft_id)
      Drafts.broadcast_changed(draft_id)
    end

    :ok
  end

  defp personalize_job(draft_id, canned_id) do
    PersonalizeDescription.new(%{draft_id: draft_id, canned_description_id: canned_id})
  end

  defp personalize_prompt(%CannedDescription{personalize_prompt: prompt})
       when prompt not in [nil, ""],
       do: @personalize_prompt <> "\n\n" <> prompt

  defp personalize_prompt(_canned), do: @personalize_prompt

  defp chosen?(%Draft{canned_description_id: id}), do: not is_nil(id)

  defp due?(%Draft{canned_description_id: id, personalization: nil}, id), do: true
  defp due?(_draft, _canned_id), do: false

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
