defmodule FlipperWeb.DescriptionLive.Form do
  use FlipperWeb, :live_view

  alias Flipper.Descriptions
  alias Flipper.Descriptions.CannedDescription

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>{@page_title}</.header>

      <.form for={@form} id="description-form" phx-change="validate" phx-submit="save">
        <.input field={@form[:title]} type="text" label="Title" />
        <.input field={@form[:body]} type="textarea" label="Body" rows="12" />
        <.input
          field={@form[:personalize_prompt]}
          type="textarea"
          label="Personalize prompt"
          rows="6"
        />
        <footer>
          <.button phx-disable-with="Saving..." variant="primary">Save</.button>
          <.button navigate={~p"/descriptions"}>Cancel</.button>
        </footer>
      </.form>
    </Layouts.app>
    """
  end

  @impl true
  def mount(params, _session, socket) do
    {:ok, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    canned = Descriptions.get_canned!(id)

    socket
    |> assign(:page_title, "Edit description")
    |> assign(:canned, canned)
    |> assign(:form, to_form(Descriptions.change_canned(canned)))
  end

  defp apply_action(socket, :new, _params) do
    canned = %CannedDescription{}

    socket
    |> assign(:page_title, "New description")
    |> assign(:canned, canned)
    |> assign(:form, to_form(Descriptions.change_canned(canned)))
  end

  @impl true
  def handle_event("validate", %{"canned_description" => params}, socket) do
    changeset = Descriptions.change_canned(socket.assigns.canned, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"canned_description" => params}, socket) do
    case save(socket.assigns.live_action, socket.assigns.canned, params) do
      {:ok, _canned} ->
        {:noreply,
         socket
         |> put_flash(:info, "Description saved.")
         |> push_navigate(to: ~p"/descriptions")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save(:edit, canned, params), do: Descriptions.update_canned(canned, params)
  defp save(:new, _canned, params), do: Descriptions.create_canned(params)
end
