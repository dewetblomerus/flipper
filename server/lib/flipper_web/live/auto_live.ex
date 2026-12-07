defmodule FlipperWeb.AutoLive do
  @moduledoc """
  Shows one pending decision at a time as its draft's page.
  """

  use FlipperWeb, :live_view

  alias Flipper.Drafts
  alias Flipper.Drafts.Decision
  alias Flipper.Ebay.Session

  # A view per decision keeps clicks and form state from reaching the next one.
  @impl true
  def render(assigns) do
    ~H"""
    <%= if @decision do %>
      {live_render(@socket, FlipperWeb.DraftLive.Show,
        id: "auto-#{@decision.kind}-#{@decision.draft_id}",
        session: %{"id" => @decision.draft_id}
      )}
    <% else %>
      <Layouts.app flash={@flash}>
        <div id="auto-empty">
          <.header>
            Nothing to decide
            <:actions>
              <.button navigate={~p"/drafts"}>Drafts</.button>
            </:actions>
          </.header>
          <h1
            :if={@cookie_needed?}
            id="auto-cookie-needed"
            class="py-12 text-center text-4xl font-bold text-balance sm:text-5xl"
          >
            Ask De Wet to refresh the cookie
          </h1>
        </div>
      </Layouts.app>
    <% end %>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Drafts.subscribe()
      Session.subscribe()
    end

    socket = assign(socket, page_title: "Auto", decision: nil)

    {:ok, socket |> assign_cookie_needed() |> advance()}
  end

  @impl true
  def handle_info({event, _id}, socket) when event in [:draft_fetched, :draft_changed] do
    {:noreply, advance(socket)}
  end

  def handle_info(:ebay_session_changed, socket) do
    {:noreply, assign_cookie_needed(socket)}
  end

  defp assign_cookie_needed(socket) do
    assign(socket, :cookie_needed?, Session.status() != :ok)
  end

  # Keeps the shown decision while it is pending.
  defp advance(socket) do
    pending = Decision.pending()

    if socket.assigns.decision in pending do
      socket
    else
      assign(socket, :decision, List.first(pending))
    end
  end
end
