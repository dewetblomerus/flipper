defmodule FlipperWeb.PromptLive.Form do
  use FlipperWeb, :live_view

  alias Flipper.Prompts
  alias Flipper.Prompts.Prompt

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        {@page_title}
        <:subtitle>{Prompts.description(@form[:slug].value)}</:subtitle>
      </.header>

      <.form for={@form} id="prompt-form" phx-change="validate" phx-submit="save">
        <.input :if={@live_action == :new} field={@form[:slug]} type="text" label="Slug" />
        <.input field={@form[:body]} type="textarea" label="Body" rows="24" />
        <footer>
          <.button phx-disable-with="Saving..." variant="primary">Save</.button>
          <.button navigate={~p"/prompts"}>Cancel</.button>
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
    prompt = Prompts.get!(id)

    socket
    |> assign(:page_title, "Edit #{prompt.slug} prompt")
    |> assign(:prompt, prompt)
    |> assign(:form, to_form(Prompts.change(prompt, %{})))
  end

  defp apply_action(socket, :new, params) do
    prompt = %Prompt{slug: params["slug"]}

    socket
    |> assign(:page_title, "New prompt")
    |> assign(:prompt, prompt)
    |> assign(:form, to_form(Prompts.change(prompt, %{})))
  end

  @impl true
  def handle_event("validate", %{"prompt" => params}, socket) do
    changeset = Prompts.change(socket.assigns.prompt, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"prompt" => params}, socket) do
    case save(socket.assigns.live_action, socket.assigns.prompt, params) do
      {:ok, _prompt} ->
        {:noreply,
         socket
         |> put_flash(:info, "Prompt saved.")
         |> push_navigate(to: ~p"/prompts")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save(:edit, prompt, params), do: Prompts.update(prompt, params)
  defp save(:new, _prompt, params), do: Prompts.create(params)
end
