defmodule FlipperWeb.RequirePrompts do
  @moduledoc """
  Sends the person to create the first prompt the app needs that's missing.
  """

  use FlipperWeb, :verified_routes

  import Phoenix.LiveView

  def on_mount(:default, _params, _session, socket) do
    case Flipper.Prompts.missing() do
      nil ->
        {:cont, socket}

      slug ->
        {:halt,
         socket
         |> put_flash(:error, "Create the #{slug} prompt first.")
         |> redirect(to: ~p"/prompts/new?#{[slug: slug]}")}
    end
  end
end
