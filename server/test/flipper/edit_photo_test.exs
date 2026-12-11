defmodule Flipper.EditPhotoTest do
  use Flipper.DataCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  import Ecto.Query

  alias Flipper.Drafts
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Workers.EditPhoto
  alias Flipper.Workers.FetchDraft

  test "the first photo is cropped, and the draft waits for its description" do
    {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=22")
    assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})

    assert [_] =
             all_enqueued(worker: Flipper.Workers.ChooseDescription, args: %{draft_id: draft.id})

    draft = Drafts.get_draft!(draft.id)
    assert draft.state == "photos_taken"
    [first, second] = draft.photos
    assert [_] = all_enqueued(worker: EditPhoto, args: %{photo_id: first.id})
    assert [] = all_enqueued(worker: EditPhoto, args: %{photo_id: second.id})

    original = File.read!(first.original_path)
    assert :ok = perform_job(EditPhoto, %{photo_id: second.id})
    refute_received {:photo_cropped, _}
    assert Drafts.get_draft!(draft.id).state == "photos_taken"

    assert :ok = perform_job(EditPhoto, %{photo_id: first.id})
    assert_received {:photo_cropped, _}
    assert Drafts.get_draft!(draft.id).state == "photos_taken"

    Flipper.Describe.describe(draft)
    draft = Drafts.get_draft!(draft.id)
    assert draft.state == "photo_edits_drafted"
    assert File.read!(first.original_path) == original

    edited = Enum.find(draft.photos, &(&1.id == first.id))
    assert edited.edited_content_type == "image/png"
    assert edited.subject_left == 1
    assert edited.subject_top == 2
    assert edited.subject_width == 3
    assert edited.subject_height == 4
    assert String.ends_with?(edited.edited_path, "/1-edited.png")
    assert File.read!(edited.edited_path) == "1.jpg 1 2 3 4 110 0"
    assert edited.brightness_percent == 110
    assert edited.rotation == 0
    assert edited.use_edited == nil

    untouched = Enum.find(draft.photos, &(&1.id == second.id))
    assert untouched.edited_path == nil
  end

  test "an edited first photo is not cropped again and can still finish the draft" do
    {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=22")
    assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})

    [first, _second] = Drafts.get_draft!(draft.id).photos

    first
    |> Photo.edit_changeset(%{
      edited_path: first.original_path,
      edited_content_type: "image/png",
      subject_left: 0,
      subject_top: 0,
      subject_width: 1,
      subject_height: 1
    })
    |> Repo.update!()

    assert Drafts.get_draft!(draft.id).state == "photos_taken"
    Flipper.Describe.describe(draft)
    assert :ok = perform_job(EditPhoto, %{photo_id: first.id})
    refute_received {:photo_cropped, _}
    assert Drafts.get_draft!(draft.id).state == "photo_edits_drafted"
  end

  test "redo edit clears the first crop and the AI steps, and enqueues them again" do
    {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=22")
    assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})

    [first, second] = Drafts.get_draft!(draft.id).photos
    Flipper.Describe.describe(draft)
    assert :ok = perform_job(EditPhoto, %{photo_id: first.id})
    assert Drafts.get_draft!(draft.id).state == "photo_edits_drafted"
    assert :ok = Photos.brighten_edit(draft, 1)
    assert :ok = Photos.rotate_edit(draft, 90)
    discard_available_jobs()

    assert {:ok, draft} = Photos.redo_edits(draft)
    draft = Drafts.get_draft!(draft.id)
    assert draft.state == "photos_taken"
    assert Enum.all?(draft.photos, &is_nil(&1.edited_path))
    assert %{canned_description_id: nil, personalization: nil} = draft
    assert [_] = all_enqueued(worker: EditPhoto, args: %{photo_id: first.id})
    assert [] = all_enqueued(worker: EditPhoto, args: %{photo_id: second.id})

    assert [_] =
             all_enqueued(worker: Flipper.Workers.ChooseDescription, args: %{draft_id: draft.id})

    assert :ok = perform_job(EditPhoto, %{photo_id: first.id})
    assert Drafts.get_draft!(draft.id).state == "photos_taken"
    Flipper.Describe.describe(draft)
    assert Drafts.get_draft!(draft.id).state == "photo_edits_drafted"
    assert Repo.get!(Photo, second.id).edited_path == nil
    assert File.read!(Repo.get!(Photo, first.id).edited_path) == "1.jpg 1 2 3 4 110 0"
    assert %{brightness_percent: 110, rotation: 0} = Repo.get!(Photo, first.id)
  end

  test "rotate edit turns the first edit and keeps its box and state" do
    {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=22")
    assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})
    [first, _second] = Drafts.get_draft!(draft.id).photos

    assert {:error, :invalid_transition} = Photos.rotate_edit(draft, 90)

    Flipper.Describe.describe(draft)
    assert :ok = perform_job(EditPhoto, %{photo_id: first.id})
    before = Repo.get!(Photo, first.id)

    assert :ok = Photos.rotate_edit(draft, 270)
    assert File.read!(before.edited_path) == "1.jpg 1 2 3 4 110 270"
    assert :ok = Photos.rotate_edit(draft, 180)
    assert File.read!(before.edited_path) == "1.jpg 1 2 3 4 110 90"

    turned = Repo.get!(Photo, first.id)
    assert DateTime.compare(turned.updated_at, before.updated_at) == :gt
    assert turned.edited_path == before.edited_path

    assert Map.take(turned, [:subject_left, :subject_top, :subject_width, :subject_height]) ==
             Map.take(before, [:subject_left, :subject_top, :subject_width, :subject_height])

    assert Drafts.get_draft!(draft.id).state == "photo_edits_drafted"
  end

  test "brightness steps render from the original and keep the rotation" do
    {draft, first} = edited_draft()
    assert :ok = Photos.rotate_edit(draft, 90)

    assert :ok = Photos.brighten_edit(draft, -1)
    assert :ok = Photos.brighten_edit(draft, -1)

    darker = Repo.get!(Photo, first.id)
    assert darker.brightness_percent == 90
    assert File.read!(darker.edited_path) == "1.jpg 1 2 3 4 90 90"
    assert DateTime.compare(darker.updated_at, first.updated_at) == :gt

    assert :ok = Photos.brighten_edit(draft, 1)
    assert File.read!(darker.edited_path) == "1.jpg 1 2 3 4 100 90"
    assert Drafts.get_draft!(draft.id).state == "photo_edits_drafted"
  end

  test "brightness stops at its limits" do
    {draft, first} = edited_draft()

    for _ <- 1..10, do: assert(:ok = Photos.brighten_edit(draft, -1))
    assert Repo.get!(Photo, first.id).brightness_percent == 50

    for _ <- 1..20, do: assert(:ok = Photos.brighten_edit(draft, 1))
    assert Repo.get!(Photo, first.id).brightness_percent == 200
  end

  test "a failed render keeps the saved brightness" do
    {draft, first} = edited_draft()
    File.rm!(first.original_path)

    assert {:error, "original photo is missing"} = Photos.brighten_edit(draft, 1)
    assert Repo.get!(Photo, first.id).brightness_percent == 110
  end

  test "an approved edit is not changed" do
    {draft, first} = edited_draft()
    {:ok, _photo} = Photos.choose_edit(first, true)

    assert {:error, :invalid_transition} = Photos.rotate_edit(draft, 90)
    assert {:error, :invalid_transition} = Photos.brighten_edit(draft, 1)
    assert File.read!(first.edited_path) == "1.jpg 1 2 3 4 110 0"
  end

  defp edited_draft do
    {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=22")
    assert :ok = perform_job(FetchDraft, %{draft_id: draft.id})
    [first, _second] = Drafts.get_draft!(draft.id).photos
    assert :ok = perform_job(EditPhoto, %{photo_id: first.id})
    Flipper.Describe.describe(draft)
    {draft, Repo.get!(Photo, first.id)}
  end

  defp discard_available_jobs do
    Repo.update_all(from(j in Oban.Job, where: j.state == "available"), set: [state: "discarded"])
  end
end
