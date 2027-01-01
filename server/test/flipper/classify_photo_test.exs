defmodule Flipper.ClassifyPhotoTest do
  use Flipper.DataCase, async: true
  use Oban.Testing, repo: Flipper.Repo

  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Workers.ClassifyPhoto

  setup do
    path = Path.join(Application.fetch_env!(:flipper, :photo_dir), "#{Ecto.UUID.generate()}.jpg")
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, "jpeg-bytes")
    on_exit(fn -> File.rm(path) end)

    photo = Repo.insert!(%Photo{original_path: path, original_content_type: "image/jpeg"})
    %{photo: photo}
  end

  defp claude_answers(fields) do
    text =
      %{has_note: true, note_text: nil, sku: nil, price: nil, condition: nil}
      |> Map.merge(fields)
      |> Jason.encode!()

    Req.Test.stub(Flipper.Ai, fn conn ->
      Req.Test.json(conn, %{
        "stop_reason" => "end_turn",
        "content" => [%{"type" => "text", "text" => text}]
      })
    end)
  end

  defp classify(photo, opts \\ []) do
    result = perform_job(ClassifyPhoto, %{photo_id: photo.id}, opts)
    {result, Repo.reload!(photo)}
  end

  test "an upload queues its classification" do
    upload = Path.join(System.tmp_dir!(), "upload-#{System.unique_integer([:positive])}.jpg")
    File.write!(upload, "jpeg-bytes")
    on_exit(fn -> File.rm(upload) end)

    [photo] =
      Photos.save_uploads([%{path: upload, content_type: "image/jpeg", filename: "a.jpg"}])

    on_exit(fn -> File.rm(photo.original_path) end)
    assert_enqueued(worker: ClassifyPhoto, args: %{photo_id: photo.id})
  end

  test "an item photo keeps no note details", %{photo: photo} do
    claude_answers(%{has_note: false, note_text: "Nike", sku: "Nike"})

    assert {:ok, %{has_note: false, note_text: nil, note_sku: nil}} = classify(photo)
  end

  test "saves a full note", %{photo: photo} do
    claude_answers(%{
      note_text: "A-12 $18.50 used",
      sku: "A-12",
      price: 18.5,
      condition: "used"
    })

    assert {:ok, saved} = classify(photo)
    assert saved.has_note
    assert saved.note_text == "A-12 $18.50 used"
    assert saved.note_sku == "A-12"
    assert Decimal.equal?(saved.note_price, Decimal.new("18.5"))
    assert saved.note_condition == "used"
  end

  test "leaves what a partial note doesn't say null", %{photo: photo} do
    claude_answers(%{note_text: "$5", price: 5})

    assert {:ok, saved} = classify(photo)
    assert Decimal.equal?(saved.note_price, 5)
    assert %{note_sku: nil, note_condition: nil} = saved
  end

  test "records a failed request on the last attempt, and retries it", %{photo: photo} do
    Req.Test.stub(Flipper.Ai, fn conn ->
      conn
      |> Plug.Conn.put_status(529)
      |> Req.Test.json(%{"error" => %{"message" => "Overloaded"}})
    end)

    assert {{:error, _reason}, %{classification_error: nil}} = classify(photo)

    assert {{:error, _reason}, failed} = classify(photo, attempt: 3)
    assert failed.classification_error == "Claude returned 529: Overloaded"
    assert failed.has_note == nil

    assert :ok = Photos.retry_classification(photo.id)
    assert Repo.reload!(photo).classification_error == nil
    assert_enqueued(worker: ClassifyPhoto, args: %{photo_id: photo.id})
  end

  test "records an error on an unread photo with no job, and leaves a queued one", %{
    photo: photo
  } do
    {:ok, job} = Oban.insert(ClassifyPhoto.new(%{photo_id: photo.id}))
    Photos.record_lost_classifications()
    assert Repo.reload!(photo).classification_error == nil

    Repo.update!(Ecto.Changeset.change(job, state: "discarded"))
    Photos.record_lost_classifications()
    assert Repo.reload!(photo).classification_error == "Reading stopped before it finished"

    assert :ok = Photos.retry_classification(photo.id)
  end
end
