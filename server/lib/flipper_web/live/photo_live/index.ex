defmodule FlipperWeb.PhotoLive.Index do
  use FlipperWeb, :live_view

  alias Flipper.Drafts.Grouping
  alias Flipper.Photos

  import FlipperWeb.PhotoComponents

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>Photos</.header>

      <.form for={@filter} id="photo-filter" phx-change="filter">
        <.input
          field={@filter[:drafted]}
          type="checkbox"
          class="toggle toggle-sm mr-2"
          role="switch"
          label="Show photos in drafts"
        />
      </.form>

      <.button
        :if={MapSet.size(@selected) > 0}
        id="delete-selected"
        phx-click="delete_selected"
        data-confirm={"Delete #{count(MapSet.size(@selected))}?"}
      >
        Delete {count(MapSet.size(@selected))}
      </.button>

      <p :if={@empty?} id="no-photos">
        {if @show_drafted?, do: "No photos yet.", else: "No photos waiting for a draft."}
      </p>

      <.table id="photos" rows={@streams.photos}>
        <:col :let={{_id, photo}} label="Select">
          <input
            :if={is_nil(photo.draft_id)}
            id={"select-#{photo.id}"}
            type="checkbox"
            class="checkbox checkbox-sm"
            checked={photo.id in @selected}
            aria-label="Select photo"
            phx-click="toggle"
            phx-value-id={photo.id}
          />
        </:col>
        <:col :let={{_id, photo}} label="Photo">
          <.link navigate={~p"/photos/#{photo}"}>
            <img
              :if={Photos.stored?(photo)}
              src={~p"/photos/#{photo}/original"}
              alt="Photo"
              loading="lazy"
              class="w-24 rounded"
            />
            <span :if={not Photos.stored?(photo)}>Deleted</span>
          </.link>
        </:col>
        <:col :let={{_id, photo}} label="Read as">
          <.classification photo={photo} />
        </:col>
        <:col :let={{_id, photo}} label="Draft">
          <.link :if={photo.draft_id} navigate={~p"/drafts/#{photo.draft}"} class="link">
            {photo.draft.title || "Draft #{photo.draft.id}"}
          </.link>
          <span :if={photo.id in @lone_notes}>No item photos</span>
        </:col>
      </.table>
    </Layouts.app>
    """
  end

  defp count(1), do: "1 photo"
  defp count(number), do: "#{number} photos"

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Photos.subscribe()

    {:ok, assign(socket, page_title: "Photos", selected: MapSet.new())}
  end

  # The switch lives in the URL, so a refresh or Back keeps it.
  @impl true
  def handle_params(params, _uri, socket) do
    show_drafted? = params["drafted"] == "true"

    {:noreply,
     socket
     |> assign(:show_drafted?, show_drafted?)
     |> assign(:filter, to_form(%{"drafted" => show_drafted?}))
     |> load()}
  end

  @impl true
  def handle_event("filter", %{"drafted" => "true"}, socket) do
    {:noreply, push_patch(socket, to: ~p"/photos?drafted=true")}
  end

  def handle_event("filter", _params, socket) do
    {:noreply, push_patch(socket, to: ~p"/photos")}
  end

  def handle_event("retry", %{"id" => id}, socket) do
    # A refused retry means the page is behind, and the reload below shows why.
    Photos.retry_classification(String.to_integer(id))
    {:noreply, load(socket)}
  end

  def handle_event("toggle", %{"id" => id}, socket) do
    id = String.to_integer(id)
    selected = socket.assigns.selected

    selected =
      if id in selected, do: MapSet.delete(selected, id), else: MapSet.put(selected, id)

    {:noreply, socket |> assign(:selected, selected) |> load()}
  end

  def handle_event("delete_selected", _params, socket) do
    deleted = socket.assigns.selected |> MapSet.to_list() |> Photos.delete_inbox_photos()

    {:noreply, socket |> put_flash(:info, "Deleted #{count(deleted)}.") |> load()}
  end

  @impl true
  def handle_info(:photos_changed, socket), do: {:noreply, load(socket)}

  # The selection and lone notes are assigned first, since streamed rows render with them.
  # A photo that is deleted or grouped into a draft leaves the selection.
  defp load(socket) do
    photos = if socket.assigns.show_drafted?, do: Photos.uploads(), else: Photos.inbox()

    inbox = for %{draft_id: nil, id: id} <- photos, into: MapSet.new(), do: id

    socket
    |> assign(:selected, MapSet.intersection(socket.assigns.selected, inbox))
    |> assign(:lone_notes, Grouping.lone_note_ids())
    |> assign(:empty?, photos == [])
    |> stream(:photos, photos, reset: true)
  end
end
