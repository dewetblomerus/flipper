defmodule Flipper.ListingsTest do
  # The Nifty sign-in is a file.
  use Flipper.DataCase, async: false
  use Oban.Testing, repo: Flipper.Repo

  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Sending
  alias Flipper.Fixtures
  alias Flipper.Listings
  alias Flipper.Nifty.Store
  alias Flipper.NiftyStub
  alias Flipper.Photos
  alias Flipper.Workers.FillListing

  setup do
    File.rm_rf!(Store.dir())
    on_exit(fn -> File.rm_rf!(Store.dir()) end)

    unfilled = Enum.map(Fixtures.listed(), fn {field, _value} -> {field, nil} end)
    guesses = [ebay_category_guess: "Home > Lamps", poshmark_category_guess: "Home > Decor"]
    draft = Fixtures.draft(unfilled ++ guesses)

    on_exit(fn -> File.rm_rf(Photos.path(Photos.draft_path(draft))) end)
    %{draft: draft}
  end

  defp connect, do: NiftyStub.sign_in()

  defp fill(draft), do: perform_job(FillListing, %{draft_id: draft.id})

  test "picks categories and the shipping policy, and fills what's required", %{draft: draft} do
    connect()
    NiftyStub.stub()
    stub_claude()

    assert :ok = fill(draft)

    assert_received {:system, "Choose the eBay" <> _}
    assert_received {:model, "claude-haiku-5-5"}
    assert_received {:model, "claude-sonnet-5-6"}
    assert_received {:system, system}
    assert system =~ "The shipping policy is USPS Ground $6.99."

    filled = Repo.reload!(draft)
    assert filled.ebay_category == "Home > Lamps > Work Lights"
    assert filled.poshmark_category == "Home > Decor > Lanterns"
    assert filled.shipping_policy == "Ground $8.99"
    assert filled.shipping_policy_id == "222"
    assert Sending.missing(filled) == ["description", "SKU", "price", "condition"]

    ebay = filled.listing_attributes["ebay"]
    assert ebay["shipping_id"] == "ship"

    assert ebay["fixed"] == [
             NiftyStub.predefined("offers", "no"),
             NiftyStub.dynamic("returns", "333", "Returns Accepted,Buyer,30 Days,Money Back,Int")
           ]

    assert ebay["guessed"] == [
             NiftyStub.predefined("type", "flashlight"),
             NiftyStub.predefined("size", "large")
           ]

    assert_received {:nifty, "search_attribute_members", arguments}
    assert arguments == %{"attributeId" => "size", "scaleId" => "us"}

    assert [%{"type" => "numeric", "inputs" => [%{"value" => 40}]}] =
             filled.listing_attributes["poshmark"]["guessed"]
  end

  test "a size Claude can't tell stays blank, and says so", %{draft: draft} do
    connect()
    NiftyStub.stub()
    stub_claude(fn -> :ok end, "Unknown")

    assert :ok = fill(draft)

    ebay = Repo.reload!(draft).listing_attributes["ebay"]
    assert ebay["guessed"] == [NiftyStub.predefined("type", "flashlight")]
    assert ["Size", "blank, fill in Nifty"] in ebay["shown"]
  end

  test "a size for another type of item stays blank", %{draft: draft} do
    connect()
    NiftyStub.stub()
    stub_claude(fn -> :ok end, "Small")

    assert :ok = fill(draft)

    ebay = Repo.reload!(draft).listing_attributes["ebay"]
    assert ebay["guessed"] == [NiftyStub.predefined("type", "flashlight")]
    assert ["Size", "blank, fill in Nifty"] in ebay["shown"]
  end

  test "a person's category is filled again, and their shipping policy stays", %{draft: draft} do
    connect()
    NiftyStub.stub()
    stub_claude()
    :ok = fill(draft)

    assert {:ok, _draft} = Listings.pick_shipping(draft.id, "111")
    assert {:ok, picked} = Listings.pick_category(draft.id, "ebay", "e2")
    assert picked.ebay_category == "Business > Other"
    assert picked.listing_attributes == nil
    assert_enqueued(worker: FillListing, args: %{draft_id: draft.id})

    :ok = fill(draft)
    assert %Draft{ebay_category_id: "e2", shipping_policy_id: "111"} = Repo.reload!(draft)
  end

  test "a shipping policy picked while Claude is asked stays", %{draft: draft} do
    connect()
    NiftyStub.stub()
    stub_claude(fn -> Drafts.update_draft(Repo.reload!(draft), shipping_policy_id: "111") end)

    :ok = fill(draft)

    assert %Draft{shipping_policy_id: "111", listing_attributes: %{}} = Repo.reload!(draft)
  end

  test "only an offered category can be picked", %{draft: draft} do
    connect()
    NiftyStub.stub()
    stub_claude()
    :ok = fill(draft)

    assert {:error, :not_offered} = Listings.pick_category(draft.id, "ebay", "nope")
  end

  test "without a sign-in it records why, and retry queues it again", %{draft: draft} do
    assert {:cancel, reason} = fill(draft)
    assert Repo.reload!(draft).listing_error == reason

    assert {:ok, %Draft{listing_error: nil}} = Listings.retry(draft.id)
    assert_enqueued(worker: FillListing, args: %{draft_id: draft.id})
  end

  test "a draft left with no job gets an error", %{draft: draft} do
    Listings.record_lost()

    assert Repo.reload!(draft).listing_error == "Choosing categories stopped before it finished"
  end

  # The first question set picks categories, the second fills the fields.
  defp stub_claude(meanwhile \\ fn -> :ok end, size \\ "Large") do
    test = self()

    Req.Test.stub(Flipper.Ai, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      %{"system" => system, "model" => model} = Jason.decode!(body)
      send(test, {:system, system})
      send(test, {:model, model})
      meanwhile.()

      answer = %{
        "ebay" => "Home > Lamps > Work Lights",
        "poshmark" => "Home > Decor > Lanterns",
        "ebay.Shipping_policy" => "Ground $8.99",
        "ebay.Type" => "Flashlight",
        "ebay.Size" => size,
        "poshmark.Original_price" => 40
      }

      Req.Test.json(conn, %{
        "stop_reason" => "end_turn",
        "content" => [%{"type" => "text", "text" => Jason.encode!(answer)}]
      })
    end)
  end
end
