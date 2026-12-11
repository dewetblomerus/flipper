defmodule FlipperWeb.DescriptionLiveTest do
  use FlipperWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Flipper.Descriptions

  test "lists, creates, edits, and deletes canned descriptions", %{conn: conn} do
    {:ok, canned} = Descriptions.create_canned(%{title: "Cosmetics", body: "Sealed."})
    {:ok, view, _html} = live(conn, ~p"/descriptions")
    assert has_element?(view, "#descriptions", "Cosmetics")

    {:ok, form, _html} = live(conn, ~p"/descriptions/new")

    assert form
           |> form("#description-form", canned_description: %{title: "", body: ""})
           |> render_change() =~ "can&#39;t be blank"

    {:ok, _view, html} =
      form
      |> form("#description-form",
        canned_description: %{title: "Towels", body: "Soft.", personalize_prompt: "Say towel."}
      )
      |> render_submit()
      |> follow_redirect(conn, ~p"/descriptions")

    assert html =~ "Towels"

    {:ok, form, _html} = live(conn, ~p"/descriptions/#{canned}/edit")

    {:ok, view, _html} =
      form
      |> form("#description-form", canned_description: %{body: "Factory sealed."})
      |> render_submit()
      |> follow_redirect(conn, ~p"/descriptions")

    assert Descriptions.get_canned!(canned.id).body == "Factory sealed."

    view |> element("#descriptions-#{canned.id} a", "Delete") |> render_click()
    refute has_element?(view, "#descriptions-#{canned.id}")
    assert Enum.map(Descriptions.list_canned(), & &1.title) == ["Towels"]
  end
end
