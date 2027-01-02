defmodule FlipperWeb.DraftLive.Index do
  use FlipperWeb, :live_view

  alias Flipper.Drafts
  alias Flipper.Photos

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} width="max-w-4xl">
      <.header>
        Listing Drafts
      </.header>

      <.form for={@filter} id="draft-filter" phx-change="filter">
        <.input
          field={@filter[:sent]}
          type="checkbox"
          class="toggle toggle-sm mr-2"
          role="switch"
          label="Show drafts sent to Nifty"
        />
      </.form>

      <.button
        :if={MapSet.size(@selected) > 0}
        id="delete-selected"
        phx-click="delete_selected"
        data-confirm={"Delete #{count(MapSet.size(@selected))} and their photos?"}
      >
        Delete {count(MapSet.size(@selected))}
      </.button>

      <.table
        id="drafts"
        rows={@streams.drafts}
        row_click={fn {_id, draft} -> JS.navigate(~p"/drafts/#{draft}") end}
      >
        <:col :let={{_id, draft}} label="Select" clickable={false}>
          <input
            :if={Drafts.deletable?(draft)}
            id={"select-#{draft.id}"}
            type="checkbox"
            class="checkbox checkbox-sm"
            checked={draft.id in @selected}
            aria-label="Select draft"
            phx-click="toggle"
            phx-value-id={draft.id}
          />
        </:col>
        <:col :let={{_id, draft}} label="">
          <img
            :if={photo = first_photo(draft)}
            src={~p"/photos/#{photo}/original"}
            alt=""
            class="size-12 rounded object-cover"
          />
        </:col>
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

    {:ok, assign(socket, page_title: "Listing Drafts", selected: MapSet.new())}
  end

  # The switch lives in the URL, so a refresh or Back keeps it.
  @impl true
  def handle_params(params, _uri, socket) do
    show_sent? = params["sent"] == "true"

    {:noreply,
     socket
     |> assign(:show_sent?, show_sent?)
     |> assign(:filter, to_form(%{"sent" => show_sent?}))
     |> load()}
  end

  @impl true
  def handle_event("filter", %{"sent" => "true"}, socket) do
    {:noreply, push_patch(socket, to: ~p"/drafts?sent=true")}
  end

  def handle_event("filter", _params, socket) do
    {:noreply, push_patch(socket, to: ~p"/drafts")}
  end

  def handle_event("toggle", %{"id" => id}, socket) do
    id = String.to_integer(id)
    selected = socket.assigns.selected

    selected =
      if id in selected, do: MapSet.delete(selected, id), else: MapSet.put(selected, id)

    {:noreply, socket |> assign(:selected, selected) |> load()}
  end

  def handle_event("delete_selected", _params, socket) do
    deleted = socket.assigns.selected |> MapSet.to_list() |> Drafts.delete_drafts()

    {:noreply, socket |> put_flash(:info, "Deleted #{count(deleted)}.") |> load()}
  end

  @impl true
  def handle_info({:draft_changed, _id}, socket), do: {:noreply, load(socket)}

  # The selection is assigned first, since streamed rows render with it. A draft that is
  # deleted or can't be deleted leaves the selection.
  defp load(socket) do
    drafts = Drafts.list_drafts(sent: socket.assigns.show_sent?)
    deletable = for draft <- drafts, Drafts.deletable?(draft), into: MapSet.new(), do: draft.id

    socket
    |> assign(:selected, MapSet.intersection(socket.assigns.selected, deletable))
    |> stream(:drafts, drafts, reset: true)
  end

  defp count(1), do: "1 draft"
  defp count(number), do: "#{number} drafts"

  defp first_photo(%{photos: [photo | _]}), do: if(Photos.stored?(photo), do: photo)
  defp first_photo(_draft), do: nil
end
