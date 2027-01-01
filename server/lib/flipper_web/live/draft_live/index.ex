defmodule FlipperWeb.DraftLive.Index do
  use FlipperWeb, :live_view

  alias Flipper.Drafts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} width="max-w-4xl">
      <.header>
        Listing Drafts
      </.header>

      <.table
        id="drafts"
        rows={@streams.drafts}
        row_click={fn {_id, draft} -> JS.navigate(~p"/drafts/#{draft}") end}
      >
        <:col :let={{_id, draft}} label="">
          <img
            :if={photo = first_photo(draft)}
            src={~p"/photos/#{photo}/original"}
            alt=""
            class="size-12 rounded object-cover"
          />
        </:col>
        <:col :let={{_id, draft}} label="Ebay draft">{draft.ebay_draft_id}</:col>
        <:col :let={{_id, draft}} label="Title">{draft.title}</:col>
        <:col :let={{_id, draft}} label="State">{draft.state}</:col>
        <:action :let={{_id, draft}}>
          <div class="sr-only">
            <.link navigate={~p"/drafts/#{draft}"}>Show</.link>
          </div>
        </:action>
      </.table>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Drafts.subscribe()

    {:ok,
     socket
     |> assign(:page_title, "Listing Drafts")
     |> stream(:drafts, Drafts.list_drafts())}
  end

  @impl true
  def handle_info({:draft_changed, _id}, socket) do
    {:noreply, stream(socket, :drafts, Drafts.list_drafts(), reset: true)}
  end

  defp first_photo(%{photos: [photo | _]}), do: photo
  defp first_photo(_draft), do: nil
end
