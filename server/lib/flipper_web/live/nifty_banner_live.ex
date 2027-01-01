defmodule FlipperWeb.NiftyBannerLive do
  @moduledoc """
  A banner atop every page while Nifty isn't connected, or refuses the sign-in.
  """

  use FlipperWeb, :live_view

  alias Flipper.Nifty

  @impl true
  def render(assigns) do
    ~H"""
    <div
      :if={@message}
      id="nifty-banner"
      role="alert"
      class="alert alert-warning m-4 flex flex-wrap items-center justify-between gap-2"
    >
      <p class="font-semibold">{@message}</p>
      <.button id="nifty-banner-open" href={~p"/nifty"}>Open Nifty</.button>
    </div>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Nifty.subscribe()

    {:ok, assign_message(socket)}
  end

  @impl true
  def handle_info(:nifty_changed, socket), do: {:noreply, assign_message(socket)}

  defp assign_message(socket), do: assign(socket, :message, message(Nifty.status()))

  defp message({:connected, _since}), do: nil
  defp message({:refused, _reason}), do: "Reconnect Nifty."
  defp message(:disconnected), do: "Connect Nifty."
end
