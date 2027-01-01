defmodule FlipperWeb.NiftyLive do
  @moduledoc """
  The Nifty connection's state, and the button that connects it.
  """

  use FlipperWeb, :live_view

  alias Flipper.Nifty

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>Nifty</.header>

      <p id="nifty-state">{describe(@status)}</p>

      <.form for={%{}} id="nifty-connect" action={~p"/nifty/connect"} method="post">
        <.button variant="primary">{action(@status)}</.button>
      </.form>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Nifty.subscribe()

    {:ok, assign(socket, page_title: "Nifty", status: Nifty.status())}
  end

  @impl true
  def handle_info(:nifty_changed, socket), do: {:noreply, assign(socket, status: Nifty.status())}

  defp describe({:connected, since}),
    do: "Connected since #{Calendar.strftime(since, "%b %-d, %Y")}."

  defp describe({:refused, reason}), do: "Nifty refused the sign-in: #{reason}"
  defp describe(:disconnected), do: "Not connected."

  defp action(:disconnected), do: "Connect"
  defp action(_status), do: "Reconnect"
end
