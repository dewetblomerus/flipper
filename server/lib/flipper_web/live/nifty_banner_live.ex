defmodule FlipperWeb.NiftyBannerLive do
  @moduledoc """
  A banner atop every page while Nifty refuses the sign-in.
  """

  use FlipperWeb, :live_view

  alias Flipper.Nifty

  @impl true
  def render(assigns) do
    ~H"""
    <div
      :if={@refused}
      id="nifty-banner"
      role="alert"
      class="alert alert-warning m-4 flex flex-wrap items-center justify-between gap-2"
    >
      <p class="font-semibold">Reconnect Nifty.</p>
      <.button id="nifty-banner-open" href={~p"/nifty"}>Open Nifty</.button>
    </div>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Nifty.subscribe()

    {:ok, assign_refused(socket)}
  end

  @impl true
  def handle_info(:nifty_changed, socket), do: {:noreply, assign_refused(socket)}

  defp assign_refused(socket) do
    assign(socket, :refused, match?({:refused, _reason}, Nifty.status()))
  end
end
