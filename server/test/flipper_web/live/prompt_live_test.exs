defmodule FlipperWeb.PromptLiveTest do
  use FlipperWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Flipper.Prompts

  @tag prompts: false
  test "a missing prompt sends every page to create it", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/prompts/new?slug=classification"}}} =
             live(conn, ~p"/drafts")

    {:ok, form, html} = live(conn, ~p"/prompts/new?slug=classification")
    assert html =~ ~s(value="classification")

    {:ok, _view, _html} =
      form
      |> form("#prompt-form", prompt: %{body: "Choose well."})
      |> render_submit()
      |> follow_redirect(conn, ~p"/prompts")

    assert {:error, {:redirect, %{to: "/prompts/new?slug=personalization"}}} =
             live(conn, ~p"/")
  end

  test "edits a prompt's body", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/prompts")
    assert has_element?(view, "#prompts", "classification")
    assert has_element?(view, "#prompts", Prompts.description("classification"))

    [classification | _] = Prompts.list()
    {:ok, form, html} = live(conn, ~p"/prompts/#{classification}/edit")
    assert html =~ "Chooses the canned description"

    assert form
           |> form("#prompt-form", prompt: %{body: ""})
           |> render_change() =~ "can&#39;t be blank"

    {:ok, _view, _html} =
      form
      |> form("#prompt-form", prompt: %{body: "Choose carefully."})
      |> render_submit()
      |> follow_redirect(conn, ~p"/prompts")

    assert Prompts.body("classification") == {:ok, "Choose carefully."}
  end
end
