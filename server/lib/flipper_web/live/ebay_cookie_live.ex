defmodule FlipperWeb.EbayCookieLive do
  @moduledoc """
  Covers every page but `/` while the eBay cookie is missing or rejected, and opens the
  Seller Hub drafts page, where the extension saves a new one.
  """

  use FlipperWeb, :live_view

  alias Flipper.Ebay.Session

  @drafts_url "https://www.ebay.com/sh/lst/drafts"
  @saved_flash_ms :timer.seconds(2)

  @impl true
  def render(assigns) do
    ~H"""
    <div
      :if={@status != :ok}
      id="ebay-cookie-popover"
      role="dialog"
      aria-modal="true"
      aria-labelledby="ebay-cookie-title"
      class="fixed inset-0 z-40 flex overflow-y-auto bg-black/60 p-4 backdrop-blur-sm"
    >
      <.focus_wrap
        id="ebay-cookie-panel"
        class="m-auto w-full max-w-lg space-y-4 rounded-2xl border border-base-300 bg-base-100 p-6 shadow-2xl"
      >
        <h2 id="ebay-cookie-title" class="text-lg font-semibold">{title(@status)}</h2>
        <p :if={@rejection} id="ebay-cookie-reason" class="text-sm text-base-content/70">
          {@rejection.error}
        </p>
        <.button
          id="ebay-cookie-open"
          href={@drafts_url}
          target="_blank"
          rel="noopener"
          variant="primary"
          autofocus
        >
          Open eBay drafts
        </.button>
      </.focus_wrap>
    </div>
    <.flash id="ebay-cookie-saved" kind={:info} flash={@flash} />
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Session.subscribe()

    {:ok,
     socket
     |> assign_session()
     |> assign(:drafts_url, @drafts_url)
     |> assign(:flash_timer, nil)}
  end

  @impl true
  def handle_info(:ebay_session_changed, %{assigns: %{status: before}} = socket) do
    case assign_session(socket) do
      %{assigns: %{status: :ok}} = socket when before != :ok -> {:noreply, flash_saved(socket)}
      %{assigns: %{status: :ok}} = socket -> {:noreply, socket}
      socket -> {:noreply, clear_flash(socket)}
    end
  end

  def handle_info(:expire_saved_flash, socket), do: {:noreply, clear_flash(socket)}

  # A new save restarts the countdown.
  defp flash_saved(%{assigns: %{flash_timer: timer}} = socket) do
    if timer, do: Process.cancel_timer(timer)

    socket
    |> put_flash(:info, "eBay cookie saved.")
    |> assign(:flash_timer, Process.send_after(self(), :expire_saved_flash, @saved_flash_ms))
  end

  defp assign_session(socket) do
    socket
    |> assign(:status, Session.status())
    |> assign(:rejection, Session.rejection())
  end

  defp title(:missing), do: "Add your eBay cookie"
  defp title(:rejected), do: "eBay rejected the cookie"
end
