defmodule Flipper.GroupingTest do
  use Flipper.DataCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Grouping
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Workers.WriteTitle

  # A photo in the inbox, taken at `second`. `has_note` is nil until it is read.
  defp photo(second, has_note, fields \\ []) do
    path = "inbox/#{Ecto.UUID.generate()}.jpg"
    File.mkdir_p!(Photos.path("inbox"))
    File.write!(Photos.path(path), "jpeg-bytes")
    on_exit(fn -> File.rm(Photos.path(path)) end)

    Repo.insert!(
      struct!(
        %Photo{
          original_path: path,
          original_content_type: "image/jpeg",
          captured_at: DateTime.add(~U[2027-01-01 12:00:00.000000Z], second),
          has_note: has_note
        },
        fields
      )
    )
  end

  defp drafts do
    drafts = Repo.all(from d in Draft, order_by: d.id, preload: :photos)
    dirs = Enum.map(drafts, &Photos.path(Photos.draft_path(&1)))
    on_exit(fn -> Enum.each(dirs, &File.rm_rf/1) end)
    drafts
  end

  defp ids(photos), do: photos |> Enum.sort_by(& &1.position) |> Enum.map(& &1.id)

  test "each note closes the group before it, in capture order" do
    # Saved out of order.
    note_a = photo(3, true, note_sku: "A-1")
    a2 = photo(2, false)
    a1 = photo(1, false)
    b1 = photo(4, false)
    note_b = photo(5, true)

    assert :ok = Grouping.group()

    assert [first, second] = drafts()
    assert ids(first.photos) == [a1.id, a2.id, note_a.id]
    assert ids(second.photos) == [b1.id, note_b.id]
    assert %{state: "grouped", sku: "A-1"} = first
    assert Enum.map(Photos.item_photos(first.id), & &1.id) == [a1.id, a2.id]
    assert_enqueued(worker: WriteTitle, args: %{draft_id: first.id})
    assert_enqueued(worker: WriteTitle, args: %{draft_id: second.id})
  end

  test "moves each photo into the draft's dated folder" do
    item = photo(1, false)
    note = photo(2, true)

    assert :ok = Grouping.group()

    assert [draft] = drafts()
    assert <<_::binary-size(14), "7", _::binary>> = draft.folder

    for moved <- [Repo.reload!(item), Repo.reload!(note)] do
      assert Path.dirname(moved.original_path) == "drafts/#{draft.folder}"
      assert File.read!(Photos.path(moved.original_path)) == "jpeg-bytes"
    end

    refute File.exists?(Photos.path(item.original_path))
    refute File.exists?(Photos.path(note.original_path))
  end

  test "photos after the last note wait for a later upload" do
    item = photo(1, false)
    assert :ok = Grouping.group()
    assert drafts() == []

    note = photo(2, true)
    assert :ok = Grouping.group()
    assert [draft] = drafts()
    assert ids(draft.photos) == [item.id, note.id]
  end

  test "a note's $0 leaves the price for a person" do
    photo(1, false)
    photo(2, true, note_price: Decimal.new(0))

    assert :ok = Grouping.group()
    assert [%{price: nil}] = drafts()
  end

  test "nothing passes an unread photo" do
    photo(1, false)
    photo(2, nil)
    photo(3, true)

    assert :ok = Grouping.group()
    assert drafts() == []
  end

  test "a note with no item photos stays in the inbox" do
    lone = photo(1, true)
    photo(2, false)
    note = photo(3, true)
    second = photo(4, true)

    assert :ok = Grouping.group()

    assert [draft] = drafts()
    assert List.last(ids(draft.photos)) == note.id
    assert Enum.map(Photos.inbox(), & &1.id) == [lone.id, second.id]
    assert Grouping.lone_note_ids() == [lone.id, second.id]
  end

  test "a failed move leaves every photo where its row says" do
    item = photo(1, false)
    note = photo(2, true)
    File.rm!(Photos.path(note.original_path))

    assert {:error, :enoent} = Grouping.group()

    assert drafts() == []
    assert Repo.reload!(item).original_path == item.original_path
    assert File.exists?(Photos.path(item.original_path))
  end
end
