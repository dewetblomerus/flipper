defmodule FlipperWeb.PhoneFlowTest do
  # The Nifty sign-in is a file.
  use FlipperWeb.ConnCase, async: false
  use Oban.Testing, repo: Flipper.Repo

  import Phoenix.LiveViewTest

  alias Flipper.Descriptions
  alias Flipper.Drafts.Draft
  alias Flipper.Nifty.Store
  alias Flipper.NiftyStub
  alias Flipper.Photos
  alias Flipper.Repo
  alias Flipper.Workers

  setup do
    File.rm_rf!(Store.dir())
    on_exit(fn -> File.rm_rf!(Store.dir()) end)

    NiftyStub.sign_in()
  end

  test "a phone draft goes from upload to sent", %{conn: conn} do
    {:ok, _canned} = Descriptions.create_canned(%{title: "Towels", body: "Soft."})
    stub_claude()
    NiftyStub.stub()

    photos =
      for {name, data} <- [{"1.jpg", "item"}, {"2.jpg", "note"}] do
        path = Path.join(System.tmp_dir!(), "flow-#{System.unique_integer([:positive])}-#{name}")
        File.write!(path, data)
        on_exit(fn -> File.rm(path) end)
        %{path: path, content_type: "image/jpeg", filename: name}
      end

    for photo <- Photos.save_uploads(photos) do
      :ok = perform_job(Workers.ClassifyPhoto, %{photo_id: photo.id})
    end

    :ok = perform_job(Workers.GroupPhotos, %{})
    draft = Repo.one!(Draft)
    on_exit(fn -> File.rm_rf(Photos.path(Photos.draft_path(draft))) end)

    args = %{draft_id: draft.id}
    :ok = perform_job(Workers.WriteTitle, args)
    :ok = perform_job(Workers.DescribeDraft, args)
    :ok = perform_job(Workers.FillListing, args)

    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    view |> element("#send-to-nifty") |> render_click()
    :ok = perform_job(Workers.SendToNifty, %{draft_id: draft.id})

    assert %{state: "sent", description: "Soft.\n\nBlue.", nifty_sent_at: %DateTime{}} =
             Repo.reload!(draft)
  end

  # One answer holds every field a job reads. The photo whose bytes are "note" is the note.
  defp stub_claude do
    Req.Test.stub(Flipper.Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      [image | _] = hd(Jason.decode!(body)["messages"])["content"]

      answer = %{
        has_note: Base.decode64!(image["source"]["data"]) == "note",
        note_text: "A-1 $5 good",
        sku: "A-1",
        price: 5,
        condition: "good",
        title: "Towels",
        personalization: "Blue.",
        ebay_category: "Home > Towels",
        poshmark_category: "Home > Bath",
        ebay: "Home > Lamps > Work Lights",
        poshmark: "Home > Decor > Lanterns",
        "ebay.Shipping_policy": "Ground $8.99",
        "ebay.Type": "Flashlight",
        "poshmark.Original_price": 40
      }

      Req.Test.json(conn, %{
        "stop_reason" => "end_turn",
        "content" => [%{"type" => "text", "text" => Jason.encode!(answer)}]
      })
    end)
  end
end
