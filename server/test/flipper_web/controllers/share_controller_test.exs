defmodule FlipperWeb.ShareControllerTest do
  use FlipperWeb.ConnCase

  alias Flipper.ExifJpeg
  alias Flipper.Photos

  @boundary "share-boundary"

  setup do
    inbox = Path.join(Application.fetch_env!(:flipper, :photo_dir), "inbox")
    on_exit(fn -> File.rm_rf!(inbox) end)
    %{inbox: inbox}
  end

  # The body Chrome posts for a share, so the endpoint parses it.
  defp share(conn, files) do
    parts =
      for {filename, type, data} <- files do
        [
          "--#{@boundary}\r\n",
          ~s(content-disposition: form-data; name="photos[]"; filename="#{filename}"\r\n),
          "content-type: #{type}\r\n\r\n",
          data,
          "\r\n"
        ]
      end

    conn
    |> put_req_header("content-type", "multipart/form-data; boundary=#{@boundary}")
    |> post("/share", IO.iodata_to_binary([parts, "--#{@boundary}--\r\n"]))
  end

  test "saves every original to the inbox, in capture order", %{conn: conn} do
    first = ExifJpeg.build("2026:12:31 15:30:12")
    second = ExifJpeg.build("2026:12:31 15:30:20")

    conn =
      share(conn, [
        {"c.png", "image/png", "no capture time"},
        {"b.jpg", "image/jpeg", second},
        {"a.jpg", "image/jpeg", first}
      ])

    assert redirected_to(conn, 303) == ~p"/share?#{[saved: 3, skipped: 0]}"

    photos = Photos.inbox()

    assert Enum.map(photos, &File.read!(Photos.path(&1.original_path))) == [
             first,
             second,
             "no capture time"
           ]

    assert Enum.all?(photos, &(Path.dirname(&1.original_path) == "inbox"))
    assert Enum.all?(photos, &is_nil(&1.draft_id))

    assert Enum.map(photos, & &1.captured_at) ==
             [~U[2026-12-31 15:30:12.000000Z], ~U[2026-12-31 15:30:20.000000Z], nil]
  end

  test "accepts a batch over the default 8 MB limit", %{conn: conn} do
    large = :binary.copy("x", 5_000_000)

    conn = share(conn, [{"a.jpg", "image/jpeg", large}, {"b.jpg", "image/jpeg", large}])

    assert redirected_to(conn, 303) == ~p"/share?#{[saved: 2, skipped: 0]}"
  end

  test "skips a file that is not an accepted image", %{conn: conn} do
    conn = share(conn, [{"a.svg", "image/svg+xml", "<svg/>"}])

    assert redirected_to(conn, 303) == ~p"/share?#{[saved: 0, skipped: 1]}"
    assert Photos.inbox() == []
  end

  test "refuses a post from another website", %{conn: conn} do
    conn =
      conn
      |> put_req_header("sec-fetch-site", "cross-site")
      |> share([{"a.jpg", "image/jpeg", "data"}])

    assert response(conn, 403)
    assert Photos.inbox() == []
  end

  test "confirms how many photos were saved", %{conn: conn} do
    html = conn |> get(~p"/share?#{[saved: 2, skipped: 1]}") |> html_response(200)

    assert html =~ "2 photos saved"
    assert html =~ "1 photo skipped"
  end

  test "pages link the manifest by the name that is served", %{conn: conn} do
    page = conn |> get("/share") |> html_response(200)
    assert page =~ ~s(<link rel="manifest" href="/manifest.webmanifest")
  end

  test "the manifest shares the accepted types to this route", %{conn: conn} do
    manifest = conn |> get("/manifest.webmanifest") |> response(200) |> Jason.decode!()

    assert %{"action" => "/share", "method" => "POST", "params" => %{"files" => [files]}} =
             manifest["share_target"]

    assert files == %{"name" => "photos[]", "accept" => Photos.upload_types()}
  end
end
