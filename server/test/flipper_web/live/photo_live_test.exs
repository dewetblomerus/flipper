defmodule FlipperWeb.PhotoLiveTest do
  use FlipperWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Repo

  defp photo(fields) do
    Repo.insert!(
      struct!(%Photo{original_path: "a.jpg", original_content_type: "image/jpeg"}, fields)
    )
  end

  test "shows what each photo was read as", %{conn: conn} do
    photo(has_note: true, note_text: "Box 4", note_sku: "A-12", note_price: Decimal.new("5"))

    {:ok, view, _html} = live(conn, ~p"/photos")

    assert has_element?(view, "#photos", "Box 4")
    assert has_element?(view, "#photos", "A-12")
    assert has_element?(view, "#photos", "$5.00")
  end

  test "follows a failure, and retries it", %{conn: conn} do
    photo = photo([])
    {:ok, view, _html} = live(conn, ~p"/photos")
    assert has_element?(view, "#photos", "Reading")

    Photos.record_classification_error(photo.id, "Claude refused")
    assert has_element?(view, "#photos", "Claude refused")

    view |> element("#retry-#{photo.id}") |> render_click()
    assert has_element?(view, "#photos", "Reading")
  end
end
