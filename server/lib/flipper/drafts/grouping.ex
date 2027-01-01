defmodule Flipper.Drafts.Grouping do
  @moduledoc """
  Turns classified inbox photos into drafts. In capture order, a sticky note closes the
  group of item photos before it.
  """

  import Ecto.Query

  alias Flipper.Drafts
  alias Flipper.Drafts.Condition
  alias Flipper.Drafts.Draft
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Repo
  alias Flipper.Workers.WriteTitle

  @doc """
  Creates a draft for each closed group. Returns `:ok` or the first `{:error, reason}`.
  """
  def group do
    {groups, _lone} = plan(Photos.inbox())

    groups
    |> Enum.map(&create_draft/1)
    |> Enum.find(:ok, &match?({:error, _}, &1))
  end

  @doc """
  The ids of inbox notes with no item photos before them.
  """
  def lone_note_ids do
    {_groups, lone} = plan(Photos.inbox())
    Enum.map(lone, & &1.id)
  end

  # Nothing passes an unread photo, which could be a note.
  defp plan(photos) do
    {_open, groups, lone} =
      photos
      |> Enum.take_while(&is_boolean(&1.has_note))
      |> Enum.reduce({[], [], []}, fn
        %Photo{has_note: false} = item, {open, groups, lone} -> {[item | open], groups, lone}
        note, {[], groups, lone} -> {[], groups, [note | lone]}
        note, {open, groups, lone} -> {[], [{Enum.reverse(open), note} | groups], lone}
      end)

    {Enum.reverse(groups), Enum.reverse(lone)}
  end

  # The files are linked into the new folder, and leave the inbox only once the database
  # points to the folder. A failure at any step leaves each photo where its row says.
  defp create_draft({items, note}) do
    draft = %Draft{folder: Ecto.UUID.generate(version: 7)}
    folder = Photos.draft_path(draft)
    dir = Photos.path(folder)
    moves = Enum.map(items ++ [note], &{&1, Path.join(folder, Path.basename(&1.original_path))})

    with :ok <- copy(moves, dir),
         {:ok, draft} <- save(draft, note, moves) do
      Enum.each(moves, fn {photo, _path} -> File.rm(Photos.path(photo.original_path)) end)
      Photos.broadcast_changed()
      Drafts.broadcast_changed(draft.id)
    else
      {:error, reason} ->
        File.rm_rf(dir)
        # Another server grouped these photos first.
        if reason == :taken, do: :ok, else: {:error, reason}
    end
  end

  defp copy(moves, dir) do
    with :ok <- File.mkdir_p(dir), do: copy(moves)
  end

  defp copy([]), do: :ok

  defp copy([{photo, path} | moves]) do
    with :ok <- link(Photos.path(photo.original_path), Photos.path(path)), do: copy(moves)
  end

  # A filesystem without hard links gets a copy.
  defp link(from, to) do
    with {:error, _reason} <- File.ln(from, to), do: File.cp(from, to)
  end

  defp save(draft, note, moves) do
    Repo.transaction(fn ->
      lock_inbox(Enum.map(moves, fn {photo, _path} -> photo.id end))

      draft =
        draft
        |> Ecto.Changeset.change(
          state: "grouped",
          sku: note.note_sku,
          price: price(note.note_price),
          condition: Condition.from_note(note.note_condition)
        )
        |> Repo.insert!()

      moves
      |> Enum.with_index(1)
      |> Enum.each(fn {{photo, path}, position} ->
        {:ok, _photo} =
          Photos.update_photo(photo, draft_id: draft.id, position: position, original_path: path)
      end)

      Drafts.insert_job(WriteTitle.new(%{draft_id: draft.id}))
      draft
    end)
  end

  # A note can say $0. A person fills in the price.
  defp price(nil), do: nil
  defp price(price), do: if(Decimal.positive?(price), do: price)

  defp lock_inbox(ids) do
    query =
      from p in Photo,
        where: p.id in ^ids and is_nil(p.draft_id),
        lock: "FOR UPDATE",
        select: p.id

    if length(Repo.all(query)) != length(ids), do: Repo.rollback(:taken)
  end
end
