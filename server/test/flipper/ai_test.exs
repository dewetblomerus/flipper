defmodule Flipper.AiTest do
  use ExUnit.Case, async: true

  alias Flipper.Ai
  alias Vix.Vips.Image
  alias Vix.Vips.Operation

  @titles ["Cosmetics", "New item"]
  @facts [{"Title", "Lipstick"}, {"Condition", "New"}]

  @described ~s({"title":"Cosmetics","personalization":" Red. ","ebay_category":"Beauty > Lips","poshmark_category":"Makeup > Lips"})

  setup do
    path = Path.join(System.tmp_dir!(), "ai-test-#{System.unique_integer([:positive])}.jpg")
    File.write!(path, "jpeg-bytes")
    on_exit(fn -> File.rm(path) end)
    %{photo: {path, "image/jpeg"}}
  end

  test "sends the title, the photo, and a schema that allows only the titles", %{photo: photo} do
    parent = self()

    Req.Test.stub(Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(parent, {:raw, body})
      send(parent, {:request, conn, Jason.decode!(body)})
      Req.Test.json(conn, answer(@described))
    end)

    assert {:ok, %{"title" => "Cosmetics", "personalization" => "Red."}} =
             Ai.describe("Choose one.", @facts, photo, @titles)

    # Claude answers in the schema's order, so it chooses before it writes.
    assert_received {:raw, raw}
    assert raw =~ ~r/"properties":\{"title".*"personalization".*"ebay_category"/s

    assert_received {:request, conn, body}
    assert conn.host == "api.anthropic.com"
    assert conn.request_path == "/v1/messages"
    assert Plug.Conn.get_req_header(conn, "x-api-key") == ["test-key"]
    assert Plug.Conn.get_req_header(conn, "anthropic-version") == ["2026-10-21"]

    assert body["model"] == "claude-sonnet-5-6"
    assert body["system"] == "Choose one."
    assert body["output_config"]["effort"] == "medium"
    assert body["output_config"]["format"]["schema"]["properties"]["title"]["enum"] == @titles

    assert [image, %{"type" => "text", "text" => "Title: Lipstick\nCondition: New"}] =
             hd(body["messages"])["content"]

    assert image["source"] == %{
             "type" => "base64",
             "media_type" => "image/jpeg",
             "data" => Base.encode64("jpeg-bytes")
           }
  end

  test "personalize sends a text schema and returns the trimmed text", %{photo: photo} do
    parent = self()

    Req.Test.stub(Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(parent, {:request, Jason.decode!(body)})
      Req.Test.json(conn, answer(~s({"personalization":" Red, unopened. "})))
    end)

    assert {:ok, "Red, unopened."} = Ai.personalize("Personalize.", @facts, photo)

    assert_received {:request, body}
    assert body["system"] == "Personalize."
    assert body["output_config"]["effort"] == "medium"

    assert body["output_config"]["format"]["schema"]["properties"] == %{
             "personalization" => %{"type" => "string"}
           }
  end

  test "personalize refuses empty text", %{photo: photo} do
    Req.Test.stub(Ai, &Req.Test.json(&1, answer(~s({"personalization":""}))))

    assert {:error, "Claude wrote no personalization"} =
             Ai.personalize("Personalize.", @facts, photo)
  end

  test "returns a refusal", %{photo: photo} do
    Req.Test.stub(Ai, &Req.Test.json(&1, %{"stop_reason" => "refusal", "content" => []}))

    assert {:error, "Claude refused"} = Ai.describe("Choose one.", @facts, photo, @titles)
  end

  test "returns the error Claude answers with", %{photo: photo} do
    Req.Test.stub(Ai, fn conn ->
      conn
      |> Plug.Conn.put_status(400)
      |> Req.Test.json(%{"error" => %{"message" => "bad request"}})
    end)

    assert {:error, "Claude returned 400: bad request"} =
             Ai.describe("Choose one.", @facts, photo, @titles)
  end

  test "refuses a photo type Claude can't read", %{photo: {path, _type}} do
    assert {:error, "Claude can't read image/heic photos"} =
             Ai.describe("Choose one.", @facts, {path, "image/heic"}, @titles)
  end

  test "read_note asks Haiku about the photo alone", %{photo: photo} do
    parent = self()

    Req.Test.stub(Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(parent, {:request, Jason.decode!(body)})
      Req.Test.json(conn, answer(~s({"has_note":false})))
    end)

    assert {:ok, %{"has_note" => false}} = Ai.read_note("Read it.", photo)

    assert_received {:request, body}
    assert body["model"] == "claude-haiku-5-5"
    refute Map.has_key?(body, "fallbacks")
    assert [%{"type" => "image"}] = hd(body["messages"])["content"]
  end

  for {name, width, height} <- [{"wide", 8200, 100}, {"heavy", 3000, 3000}] do
    test "sends a smaller copy of a #{name} photo, and keeps the file", %{photo: {path, _type}} do
      data = png(unquote(name), unquote(width), unquote(height))
      File.write!(path, data)
      parent = self()

      Req.Test.stub(Ai, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(parent, {:request, Jason.decode!(body)})
        Req.Test.json(conn, answer(~s({"has_note":false})))
      end)

      assert {:ok, _answer} = Ai.read_note("Read it.", {path, "image/png"})

      assert_received {:request, body}
      assert [%{"source" => source}] = hd(body["messages"])["content"]
      assert source["media_type"] == "image/jpeg"

      {:ok, sent} = Image.new_from_buffer(Base.decode64!(source["data"]))
      assert max(Image.width(sent), Image.height(sent)) == 2576
      assert File.read!(path) == data
    end
  end

  # Uncompressed, a big enough square passes the byte limit.
  defp png("heavy", width, height) do
    {:ok, image} = Operation.black(width, height)
    {:ok, data} = Image.write_to_buffer(image, ".png[compression=0]")
    true = byte_size(data) > 7_500_000
    data
  end

  defp png("wide", width, height) do
    {:ok, image} = Operation.black(width, height)
    {:ok, data} = Image.write_to_buffer(image, ".png")
    data
  end

  defp answer(text) do
    %{"stop_reason" => "end_turn", "content" => [%{"type" => "text", "text" => text}]}
  end
end
