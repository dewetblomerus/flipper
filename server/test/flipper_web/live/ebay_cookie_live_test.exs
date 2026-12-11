defmodule FlipperWeb.EbayCookieLiveTest do
  use FlipperWeb.ConnCase, async: false
  use Oban.Testing, repo: Flipper.Repo

  import Phoenix.LiveViewTest

  alias Flipper.Drafts
  alias Flipper.Ebay.Session
  alias Flipper.Workers.EditPhoto
  alias Flipper.Workers.FetchDraft
  alias Flipper.Workers.UpdateEbayDraft

  setup do
    path = Application.fetch_env!(:flipper, :ebay_cookie_path)
    rejected = path <> ".rejected"
    previous = Application.get_env(:flipper, :ebay_cookie)
    File.rm(path)
    File.rm(rejected)
    Application.put_env(:flipper, :ebay_cookie, nil)
    Session.refresh()

    on_exit(fn ->
      File.rm(path)
      File.rm(rejected)

      if is_binary(previous) and previous != "" do
        Application.put_env(:flipper, :ebay_cookie, previous)
      else
        Application.delete_env(:flipper, :ebay_cookie)
      end

      Session.refresh()
    end)

    %{path: path}
  end

  test "asks for De Wet and opens the drafts page in a new tab", %{conn: conn} do
    {:ok, view, _html} = live_isolated(conn, FlipperWeb.EbayCookieLive)

    assert has_element?(view, "#ebay-cookie-banner", "Ask De Wet to refresh the eBay cookie.")

    assert has_element?(
             view,
             ~s(a#ebay-cookie-open[href="https://www.ebay.com/sh/lst/drafts"][target="_blank"])
           )
  end

  test "hides when another server saves the cookie", %{conn: conn, path: path} do
    {:ok, view, _html} = live_isolated(conn, FlipperWeb.EbayCookieLive)

    File.write!(path, "other-server")
    :ok = Session.refresh()

    refute has_element?(view, "#ebay-cookie-banner")
  end

  test "says the cookie is saved, then the notice expires", %{conn: conn} do
    {:ok, view, _html} = live_isolated(conn, FlipperWeb.EbayCookieLive)

    :ok = Session.set("secret-value")
    assert has_element?(view, "#ebay-cookie-saved", "eBay cookie saved.")
    refute render(view) =~ "secret-value"

    send(view.pid, :expire_saved_flash)
    refute has_element?(view, "#ebay-cookie-saved")
  end

  test "returns when eBay rejects the cookie", %{conn: conn} do
    {:ok, view, _html} = live_isolated(conn, FlipperWeb.EbayCookieLive)
    :ok = Session.set("secret-value")

    :ok = Session.reject("secret-value", 429, "eBay returned 429")

    assert has_element?(view, "#ebay-cookie-banner", "Ask De Wet to refresh the eBay cookie.")
    assert has_element?(view, "#ebay-cookie-reason", "eBay returned 429")
    refute has_element?(view, "#ebay-cookie-saved")
    refute render(view) =~ "secret-value"
  end

  test "every page has the banner only while the cookie is needed", %{conn: conn} do
    {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=1")

    paths = [
      ~p"/",
      ~p"/drafts",
      ~p"/drafts/new",
      ~p"/drafts/#{draft}",
      ~p"/descriptions",
      ~p"/descriptions/new",
      ~p"/prompts",
      ~p"/prompts/new"
    ]

    for path <- paths, do: assert(banner?(conn, path))

    :ok = Session.set("secret-value")

    for path <- paths, do: refute(banner?(conn, path))
  end

  test "the prompt form saves while the cookie is needed", %{conn: conn} do
    [prompt | _] = Flipper.Prompts.list()
    {:ok, form, _html} = live(conn, ~p"/prompts/#{prompt}/edit")

    form
    |> form("#prompt-form", prompt: %{body: "Choose well."})
    |> render_submit()

    assert Flipper.Prompts.body(prompt.slug) == {:ok, "Choose well."}
  end

  test "a pick on / with a rejected cookie queues the eBay update", %{conn: conn} do
    %{photos: [photo]} = draft = pending_pick()
    :ok = Session.set("secret-value")
    :ok = Session.reject("secret-value", 429, "eBay returned 429")
    {:ok, view, _html} = live(conn, ~p"/")

    view
    |> find_live_child("auto-photo_pick-#{draft.id}")
    |> element("#photo-#{photo.id}-original")
    |> render_click()

    assert_enqueued(worker: UpdateEbayDraft, args: %{draft_id: draft.id})
  end

  defp pending_pick do
    {:ok, draft} = Drafts.paste_url("https://www.ebay.com/lstng?draft_id=2")
    :ok = perform_job(FetchDraft, %{draft_id: draft.id})
    %{photos: [photo]} = Drafts.get_draft!(draft.id)
    :ok = perform_job(EditPhoto, %{photo_id: photo.id})
    Flipper.Describe.describe(draft)
    Drafts.get_draft!(draft.id)
  end

  # The banner is its own LiveView in the root layout, outside each page's view.
  defp banner?(conn, path) do
    conn
    |> get(path)
    |> html_response(200)
    |> LazyHTML.from_document()
    |> LazyHTML.query("#ebay-cookie-banner")
    |> LazyHTML.to_tree() != []
  end
end
