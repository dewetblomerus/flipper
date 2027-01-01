defmodule FlipperWeb.PhotoLive.Index do
  use FlipperWeb, :live_view

  alias Flipper.Drafts.Grouping
  alias Flipper.Photos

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

      <p :if={@empty?} id="no-photos">
        {if @show_drafted?, do: "No photos yet.", else: "No photos waiting for a draft."}
      </p>

      <.table id="photos" rows={@streams.photos}>
        <:col :let={{_id, photo}} label="Photo">
          <img src={~p"/photos/#{photo}"} alt="" loading="lazy" class="w-24 rounded" />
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

  defp classification(%{photo: %{classification_error: error}} = assigns) when is_binary(error) do
    ~H"""
    <p class="text-error">{@photo.classification_error}</p>
    <.button id={"retry-#{@photo.id}"} phx-click="retry" phx-value-id={@photo.id}>Retry</.button>
    """
  end

  defp classification(%{photo: %{has_note: nil}} = assigns), do: ~H"Reading"
  defp classification(%{photo: %{has_note: false}} = assigns), do: ~H"Item"

  defp classification(assigns) do
    ~H"""
    <p class="font-semibold">Note</p>
    <p class="whitespace-pre-line">{@photo.note_text}</p>
    <dl>
      <div :for={{label, value} <- details(@photo)}>
        <dt class="inline">{label}:</dt>
        <dd class="inline">{value}</dd>
      </div>
    </dl>
    """
  end

  defp details(photo) do
    [
      {"SKU", photo.note_sku},
      {"Price", photo.note_price && dollars(photo.note_price)},
      {"Condition", photo.note_condition}
    ]
    |> Enum.filter(fn {_label, value} -> value end)
  end

  defp dollars(price), do: "$" <> (price |> Decimal.round(2) |> Decimal.to_string(:normal))

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Photos.subscribe()

    {:ok, assign(socket, :page_title, "Photos")}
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

  @impl true
  def handle_info(:photos_changed, socket), do: {:noreply, load(socket)}

  # The lone notes are assigned first, since streamed rows render with them.
  defp load(socket) do
    photos = if socket.assigns.show_drafted?, do: Photos.uploads(), else: Photos.inbox()

    socket
    |> assign(:lone_notes, Grouping.lone_note_ids())
    |> assign(:empty?, photos == [])
    |> stream(:photos, photos, reset: true)
  end
end
