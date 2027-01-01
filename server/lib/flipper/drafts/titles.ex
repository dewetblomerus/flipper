defmodule Flipper.Drafts.Titles do
  @moduledoc """
  Claude's title for a draft made from phone photos.
  """

  import Ecto.Query

  alias Flipper.Ai
  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Prompts
  alias Flipper.Repo
  alias Flipper.Workers.WriteTitle

  # eBay's limits on a title's length and a listing's photos.
  @max_length 80
  @max_photos 24

  @rules "Write one title of at most #{@max_length} characters, in plain text."

  @doc """
  Writes the title and moves the draft to `titled`. A titled draft stays as it is.
  """
  def write(draft_id) do
    case Repo.get!(Draft, draft_id) do
      %Draft{state: "grouped"} -> ask(draft_id)
      %Draft{} -> :ok
    end
  end

  def record_error(draft_id, reason) when is_binary(reason) do
    Repo.update_all(from(d in Draft, where: d.id == ^draft_id), set: [title_error: reason])
    Drafts.broadcast_changed(draft_id)
  end

  @doc """
  Records an error on each untitled draft with no job left to title it.
  """
  def record_lost do
    queued =
      from j in Oban.Job,
        where: j.worker == ^inspect(WriteTitle),
        where: j.state in ["suspended", "scheduled", "available", "executing", "retryable"],
        where: fragment("(?->>'draft_id')::bigint", j.args) == parent_as(:draft).id

    lost =
      from d in Draft,
        as: :draft,
        where: d.state == "grouped" and is_nil(d.title_error),
        where: not exists(queued),
        select: d.id

    lost
    |> Repo.all()
    |> Enum.each(&record_error(&1, "Writing stopped before it finished"))
  end

  @doc """
  Clears a failed title, and asks Claude again.
  """
  def retry(draft_id) do
    result =
      Repo.transaction(fn ->
        with %Draft{title_error: error} = draft when is_binary(error) <-
               Drafts.lock_draft(draft_id),
             {:ok, _draft} <- Drafts.update_draft(draft, title_error: nil),
             {:ok, %Oban.Job{conflict?: false}} <-
               Oban.insert(WriteTitle.new(%{draft_id: draft_id})) do
          :ok
        else
          {:ok, %Oban.Job{conflict?: true}} -> Repo.rollback(:job_already_queued)
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:nothing_to_retry)
        end
      end)

    with {:ok, :ok} <- result do
      Drafts.broadcast_changed(draft_id)
      :ok
    end
  end

  defp ask(draft_id) do
    with {:ok, prompt} <- Prompts.body("title"),
         {:ok, files} <- files(draft_id),
         {:ok, title} <- Ai.write_title(prompt <> "\n\n" <> @rules, facts(draft_id), files) do
      save(draft_id, shorten(title))
    end
  end

  defp files(draft_id) do
    files =
      draft_id
      |> Photos.item_photos()
      |> Enum.take(@max_photos)
      |> Enum.map(&Photos.photo_file/1)

    if files != [] and Enum.all?(files, &match?({:ok, _, _}, &1)) do
      {:ok, Enum.map(files, fn {:ok, path, type} -> {path, type} end)}
    else
      {:error, "an item photo is missing"}
    end
  end

  # What the note says, as `{label, value}`. The SKU and price stay out of the title.
  defp facts(draft_id) do
    note = Repo.one!(from p in Photo, where: p.draft_id == ^draft_id and p.has_note)

    Enum.reject(
      [{"Note", note.note_text}, {"Condition", note.note_condition}],
      fn {_label, value} -> is_nil(value) end
    )
  end

  # A long title is cut at its last whole word.
  defp shorten(title) do
    if String.length(title) <= @max_length do
      title
    else
      title
      |> String.slice(0, @max_length + 1)
      |> String.replace(~r/\s+\S*$/u, "")
      |> String.slice(0, @max_length)
    end
  end

  defp save(draft_id, title) do
    {:ok, _result} =
      Repo.transaction(fn ->
        case Drafts.lock_draft(draft_id) do
          %Draft{state: "grouped"} = draft ->
            {:ok, draft} = Drafts.update_draft(draft, title: title, title_error: nil)
            {:ok, _draft} = Drafts.transition(draft, :titled)

          _draft ->
            :ok
        end
      end)

    Drafts.broadcast_changed(draft_id)
  end
end
