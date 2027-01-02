defmodule FlipperWeb.PhotoLive.Show do
  use FlipperWeb, :live_view

  alias Flipper.Photos

  import FlipperWeb.PhotoComponents

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        Photo
        <:actions>
          <.button navigate={~p"/photos"}>All photos</.button>
          <.button
            :if={is_nil(@photo.draft_id)}
            id="delete-photo"
            phx-click="delete"
            data-confirm="Delete this photo?"
          >
            Delete
          </.button>
        </:actions>
      </.header>

      <img
        :if={Photos.stored?(@photo)}
        src={~p"/photos/#{@photo}/original"}
        alt="Photo"
        class="max-w-full rounded-lg"
      />
      <p :if={not Photos.stored?(@photo)} id="photo-deleted">Photo deleted.</p>
      <div id="read-as"><.classification photo={@photo} /></div>
      <.link
        :if={@photo.draft_id}
        id="photo-draft"
        navigate={~p"/drafts/#{@photo.draft_id}"}
        class="link"
      >
        View draft
      </.link>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    if connected?(socket), do: Photos.subscribe()

    {:ok, assign(socket, page_title: "Photo", photo: Photos.get_photo!(id))}
  end

  @impl true
  def handle_event("delete", _params, socket) do
    case Photos.delete_inbox_photos([socket.assigns.photo.id]) do
      1 ->
        {:noreply, socket |> put_flash(:info, "Photo deleted.") |> push_navigate(to: ~p"/photos")}

      # The page is behind: the photo joined a draft or is already gone.
      0 ->
        {:noreply, reload(socket)}
    end
  end

  def handle_event("retry", _params, socket) do
    # A refused retry means the page is behind, and the reload shows why.
    Photos.retry_classification(socket.assigns.photo.id)
    {:noreply, reload(socket)}
  end

  @impl true
  def handle_info(:photos_changed, socket), do: {:noreply, reload(socket)}

  defp reload(socket) do
    case Photos.get_photo(socket.assigns.photo.id) do
      nil -> push_navigate(socket, to: ~p"/photos")
      photo -> assign(socket, :photo, photo)
    end
  end
end
