defmodule FlipperWeb.SendToNiftyTest do
  # The Nifty sign-in is a file.
  use FlipperWeb.ConnCase, async: false
  use Oban.Testing, repo: Flipper.Repo

  import Phoenix.LiveViewTest

  alias Flipper.Drafts
  alias Flipper.Drafts.Condition
  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Sending
  alias Flipper.Fixtures
  alias Flipper.Nifty
  alias Flipper.Nifty.Store
  alias Flipper.Repo
  alias Flipper.Workers.SendToNifty

  @item "11111111-1111-4111-8111-111111111111"

  setup do
    File.rm_rf!(Store.dir())
    on_exit(fn -> File.rm_rf!(Store.dir()) end)

    Store.write_session(%{
      "access_token" => "token",
      "expires_at" => System.os_time(:second) + 3600,
      "signed_in_at" => System.os_time(:second)
    })

    :ok
  end

  test "Send to Nifty makes a draft item with its photos, and marks the draft sent", %{conn: conn} do
    draft = phone_draft()
    stub_nifty()
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

    view |> element("#send-to-nifty") |> render_click()
    assert has_element?(view, "#sending")
    assert :ok = run(draft)

    assert_received {:tool, "create_draft_item", arguments}

    assert arguments == %{
             "title" => "Blue towel",
             "description" => "Soft.",
             "condition" => "GOOD",
             "price" => 12.5,
             "sku" => "A-1",
             "marketplaces" => ["eBay", "Poshmark"]
           }

    assert_received {:upload, "jpeg-1"}
    assert_received {:upload, "jpeg-2"}
    refute_received {:upload, _note}

    assert_received {:tool, "edit_item",
                     %{"itemId" => @item, "photos" => ["upl_1", "upl_2"]} = edit}

    assert map_size(edit) == 3

    assert edit["listings"] == [
             %{"id" => "listing_e", "category" => "e1", "attributes" => []},
             %{"id" => "listing_p", "category" => "p1", "attributes" => []}
           ]

    assert_received {:tool, "apply_item_edits_action", %{"itemId" => @item}}

    assert %{state: "sent", nifty_item_id: @item, nifty_sent_at: %DateTime{}} =
             Repo.get!(Draft, draft.id)

    assert has_element?(view, "#nifty-item[href$='#{@item}']")
    refute has_element?(view, "#send-to-nifty")
  end

  test "the home page shows the next draft as soon as one is sent", %{conn: conn} do
    first = phone_draft()
    second = phone_draft()
    {:ok, view, _html} = live(conn, ~p"/")

    child = find_live_child(view, "auto-send-#{first.id}")
    child |> element("#send-to-nifty") |> render_click()

    assert has_element?(view, "#auto-send-#{second.id}")
    refute has_element?(view, "#auto-send-#{first.id}")
  end

  test "a draft is offered once its description is written", %{conn: conn} do
    draft = phone_draft(description: nil)
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#auto-empty")

    Repo.get!(Draft, draft.id)
    |> Ecto.Changeset.change(description: "Soft.")
    |> Repo.update!()

    Drafts.broadcast_changed(draft.id)
    assert has_element?(view, "#auto-send-#{draft.id}")
  end

  test "Edit marks the blank fields and saves only with all of them", %{conn: conn} do
    draft = phone_draft(price: nil, condition: nil)
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")

    view |> element("#edit-draft") |> render_click()

    assert has_element?(view, "#edit-form", "can't be blank")
    assert has_element?(view, "#edit_price.input-error")
    assert has_element?(view, "#edit_condition.select-error")
    refute has_element?(view, "#edit_title.input-error")
    assert has_element?(view, "#edit_price[required][phx-mounted]")
    refute has_element?(view, "#edit_condition[phx-mounted]")

    blank = %{title: " ", description: "", price: "", sku: "", condition: ""}
    html = view |> form("#edit-form", edit: blank) |> render_submit()

    assert length(String.split(html, "can&#39;t be blank")) == 6
    assert has_element?(view, "#edit-form")
    assert Repo.get!(Draft, draft.id).title == draft.title
  end

  test "Edit saves the title, description, price, SKU, and condition", %{conn: conn} do
    draft = phone_draft(price: nil, condition: nil)
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    assert has_element?(view, "#missing", "price, condition")
    assert has_element?(view, "#send-to-nifty[disabled]")

    view |> element("#edit-draft") |> render_click()

    edit = %{
      title: "Green towel",
      description: "Very soft.",
      price: "8.00",
      sku: "B-2",
      condition: "NEW"
    }

    assert view |> form("#edit-form", edit: %{price: "0"}) |> render_change() =~
             "must be greater than 0"

    view |> form("#edit-form", edit: edit) |> render_submit()

    assert has_element?(view, "h1", "Green towel")
    assert has_element?(view, "#listing-details", "$8.00")
    assert has_element?(view, "#listing-details", "New with tags")
    refute has_element?(view, "#missing")
    refute has_element?(view, "#send-to-nifty[disabled]")
    assert %{sku: "B-2", description: "Very soft."} = Repo.get!(Draft, draft.id)
  end

  test "nothing incomplete is sent" do
    draft = phone_draft(sku: nil)

    assert {:error, :incomplete} = Sending.send_to_nifty(draft.id)
    assert [] = all_enqueued(worker: SendToNifty)
  end

  test "a refusal from Nifty returns the draft to review, to send again", %{conn: conn} do
    draft = phone_draft()
    stub_nifty(create: :rejected)
    {:ok, _draft} = Sending.send_to_nifty(draft.id)

    assert {:cancel, _} = run(draft)

    assert %{state: "titled", nifty_create_started_at: nil} = Repo.get!(Draft, draft.id)
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    assert has_element?(view, "#nifty-error", "Poshmark is not connected")
    assert has_element?(view, "#send-to-nifty")
  end

  test "a create with no answer is not repeated until a person says so", %{conn: conn} do
    draft = phone_draft()
    stub_nifty(create: :lost)
    {:ok, _draft} = Sending.send_to_nifty(draft.id)
    assert {:cancel, message} = run(draft)
    assert message =~ "Check Nifty"
    assert_received {:tool, "create_draft_item", _}

    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    refute has_element?(view, "#send-to-nifty")

    stub_nifty()
    view |> element("#send-again") |> render_click()
    assert :ok = run(draft)
    assert_received {:tool, "create_draft_item", _}
    assert Repo.get!(Draft, draft.id).state == "sent"
  end

  test "sending again reuses the item, and brings it up to date" do
    draft = phone_draft()
    stub_nifty(apply: :failed)
    {:ok, _draft} = Sending.send_to_nifty(draft.id)
    assert {:cancel, _} = run(draft)
    assert_received {:tool, "create_draft_item", _}
    assert_received {:upload, _}
    assert_received {:upload, _}

    stub_nifty(pending: [%{change: %{field: "MEDIA"}}], images: ["img_1"])
    {:ok, _draft} = Sending.send_to_nifty(draft.id)
    assert :ok = run(draft)

    refute_received {:tool, "create_draft_item", _}
    refute_received {:upload, _}
    assert_received {:tool, "edit_item", first}
    refute Map.has_key?(first, "title")
    assert_received {:tool, "edit_item", again}
    assert again["title"] == "Blue towel"
    refute Map.has_key?(again, "photos")
    assert Repo.get!(Draft, draft.id).state == "sent"
  end

  test "a field Nifty refuses leaves the draft sent, with a note", %{conn: conn} do
    size = %{"type" => "enum", "attributeId" => "size", "members" => []}
    attributes = Fixtures.listed()[:listing_attributes]
    draft = phone_draft(listing_attributes: put_in(attributes, ["ebay", "guessed"], [size]))
    stub_nifty()
    {:ok, _draft} = Sending.send_to_nifty(draft.id)

    assert :ok = run(draft)

    assert Repo.get!(Draft, draft.id).state == "sent"
    {:ok, view, _html} = live(conn, ~p"/drafts/#{draft}")
    assert has_element?(view, "#listing-error", "Size is not valid")
    assert has_element?(view, "#nifty-category", "Home > Lamps")
  end

  test "an item that is no longer a draft is left alone" do
    draft = phone_draft(nifty_item_id: @item)
    stub_nifty(listing_status: "LISTED")
    {:ok, _draft} = Sending.send_to_nifty(draft.id)

    assert {:cancel, message} = run(draft)

    assert message =~ "no longer only a draft"
    refute_received {:tool, "edit_item", _}
    refute_received {:tool, "apply_item_edits_action", _}
  end

  test "edits that would republish are not applied" do
    draft = phone_draft()
    stub_nifty(republish: ["eBay"])
    {:ok, _draft} = Sending.send_to_nifty(draft.id)

    assert {:cancel, _} = run(draft)

    refute_received {:tool, "apply_item_edits_action", _}
  end

  test "a refused sign-in during a send is saved" do
    draft = phone_draft()
    Req.Test.stub(Nifty, &Plug.Conn.send_resp(&1, 401, ""))
    {:ok, _draft} = Sending.send_to_nifty(draft.id)

    assert {:cancel, "Nifty returned 401"} = run(draft)

    assert {:refused, _} = Nifty.status()
    assert Repo.get!(Draft, draft.id).state == "titled"
  end

  test "a send with no job left returns to review" do
    draft = phone_draft()
    {:ok, _draft} = Sending.send_to_nifty(draft.id)
    Repo.update_all(Oban.Job, set: [state: "discarded"])

    assert :ok = Sending.record_lost()

    assert %{state: "titled", nifty_error: "Sending stopped before it finished"} =
             Repo.get!(Draft, draft.id)
  end

  test "a note's words pick a condition only when they name one" do
    assert Condition.from_note(" New Without Tags ") == "LIKE_NEW"
    assert Condition.from_note("small stain") == nil
    assert Condition.from_note(nil) == nil
  end

  # Runs the send, and ends the queued job as Oban would.
  defp run(draft) do
    result = perform_job(SendToNifty, %{draft_id: draft.id})
    Repo.update_all(Oban.Job, set: [state: "completed"])
    result
  end

  defp phone_draft(fields \\ []) do
    draft =
      %Draft{
        state: "titled",
        folder: Ecto.UUID.generate(version: 7),
        title: "Blue towel",
        description: "Soft.",
        sku: "A-1",
        price: Decimal.new("12.50"),
        condition: "GOOD"
      }
      |> struct!(Fixtures.listed())
      |> struct!(fields)
      |> Repo.insert!()

    for {position, note?} <- [{1, false}, {2, false}, {3, true}],
        do: Fixtures.photo(draft, position, has_note: note?)

    draft
  end

  # Nifty, with one item. Each tool call and upload is reported to the test.
  defp stub_nifty(opts \\ []) do
    parent = self()
    {:ok, photos} = Agent.start(fn -> {0, opts[:images] || []} end)

    Req.Test.stub(Nifty, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)

      if conn.method == "PUT" do
        send(parent, {:upload, body})
        Plug.Conn.send_resp(conn, 200, "")
      else
        mcp(conn, Jason.decode!(body), opts, parent, photos)
      end
    end)
  end

  defp mcp(
         conn,
         %{"method" => "tools/call", "id" => id, "params" => params},
         opts,
         parent,
         photos
       ) do
    %{"name" => name, "arguments" => arguments} = params
    send(parent, {:tool, name, arguments})

    case tool(name, arguments, opts, photos) do
      :lost ->
        Plug.Conn.send_resp(conn, 502, "")

      {:error, message} ->
        result = %{isError: true, content: [%{type: "text", text: message}]}
        Req.Test.json(conn, %{jsonrpc: "2.0", id: id, result: result})

      data ->
        Req.Test.json(conn, %{jsonrpc: "2.0", id: id, result: %{structuredContent: data}})
    end
  end

  defp mcp(conn, %{"id" => id}, _opts, _parent, _photos),
    do: Req.Test.json(conn, %{jsonrpc: "2.0", id: id, result: %{}})

  defp mcp(conn, _notification, _opts, _parent, _photos), do: Plug.Conn.send_resp(conn, 202, "")

  defp tool("create_draft_item", _arguments, opts, _photos) do
    case opts[:create] do
      :rejected -> {:error, "Poshmark is not connected"}
      :lost -> :lost
      nil -> %{itemId: @item}
    end
  end

  defp tool("get_inventory_item", _arguments, opts, photos) do
    {_count, images} = Agent.get(photos, & &1)
    status = opts[:listing_status] || "DRAFTED"

    listings =
      for {marketplace, id} <- [{"eBay", "listing_e"}, {"Poshmark", "listing_p"}],
          do: %{id: id, marketplace: marketplace, status: status}

    %{item: %{listings: listings, imageIds: images}}
  end

  defp tool("get_photo_upload_url", _arguments, _opts, photos) do
    count =
      Agent.get_and_update(photos, fn {count, images} -> {count + 1, {count + 1, images}} end)

    %{
      uploadId: "upl_#{count}",
      uploadUrl: "https://upload.test/#{count}",
      contentType: "image/jpeg"
    }
  end

  defp tool("get_pending_edits", _arguments, opts, _photos),
    do: %{pendingEdits: opts[:pending] || []}

  defp tool("edit_item", %{"listings" => [%{"attributes" => [_]} = first | _]}, _opts, _photos)
       when not is_map_key(first, "category"),
       do: {:error, "Size is not valid"}

  defp tool("edit_item", arguments, opts, photos) do
    if ids = arguments["photos"],
      do: Agent.update(photos, fn {count, _images} -> {count, ids} end)

    %{errors: [], marketplacesToRepublish: opts[:republish] || []}
  end

  defp tool("apply_item_edits_action", _arguments, opts, _photos) do
    if opts[:apply] == :failed, do: {:error, "Try later"}, else: %{status: "EXECUTED"}
  end
end
