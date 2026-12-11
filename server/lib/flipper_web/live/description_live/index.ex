defmodule FlipperWeb.DescriptionLive.Index do
  use FlipperWeb, :live_view

  alias Flipper.Descriptions

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        Descriptions
        <:actions>
          <.button id="new-description" variant="primary" navigate={~p"/descriptions/new"}>
            <.icon name="hero-plus" /> New description
          </.button>
        </:actions>
      </.header>

      <.table id="descriptions" rows={@streams.descriptions}>
        <:col :let={{_id, canned}} label="Title">{canned.title}</:col>
        <:col :let={{_id, canned}} label="Body">
          <span class="line-clamp-2">{canned.body}</span>
        </:col>
        <:action :let={{_id, canned}}>
          <.link navigate={~p"/descriptions/#{canned}/edit"}>Edit</.link>
        </:action>
        <:action :let={{id, canned}}>
          <.link
            phx-click={JS.push("delete", value: %{id: canned.id}) |> hide("##{id}")}
            data-confirm="Delete this description?"
          >
            Delete
          </.link>
        </:action>
      </.table>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Descriptions")
     |> stream(:descriptions, Descriptions.list_canned())}
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    canned = Descriptions.get_canned!(id)
    {:ok, _canned} = Descriptions.delete_canned(canned)
    {:noreply, stream_delete(socket, :descriptions, canned)}
  end
end
