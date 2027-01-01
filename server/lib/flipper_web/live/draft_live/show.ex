defmodule FlipperWeb.DraftLive.Show do
  use FlipperWeb, :live_view

  alias Flipper.Descriptions
  alias Flipper.Drafts
  alias Flipper.Drafts.Sending
  alias Flipper.Drafts.Titles
  alias Flipper.Photos
  alias FlipperWeb.DraftLive.Description
  alias FlipperWeb.DraftLive.PhoneDraft

  # The photo pick is locked from its approval on.
  @photo_locked ~w(photo_edits_approved finished)

  @impl true
  def render(%{draft: %{folder: folder}} = assigns) when is_binary(folder) do
    ~H"""
    <PhoneDraft.page
      draft={@draft}
      flash={@flash}
      form={@description_form}
      canned={@canned}
      edit_form={@edit_form}
    />
    """
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} width="max-w-5xl">
      <.header>
        {heading(@draft)}
        <:actions>
          <.button
            :if={editable?(@draft)}
            id="brightness-down"
            phx-click="brighten"
            phx-value-direction="-1"
            aria-label="Decrease brightness"
            disabled={brightness(@draft) <= Photos.brightness_range().first}
          >
            <.icon name="hero-minus" /> Brightness
          </.button>
          <.button
            :if={editable?(@draft)}
            id="brightness-up"
            phx-click="brighten"
            phx-value-direction="1"
            aria-label="Increase brightness"
            disabled={brightness(@draft) >= Photos.brightness_range().last}
          >
            <.icon name="hero-plus" /> Brightness
          </.button>
          <.button
            :if={editable?(@draft)}
            id="rotate-left"
            phx-click="rotate"
            phx-value-degrees="270"
          >
            <.icon name="hero-arrow-uturn-left" /> Rotate left
          </.button>
          <.button
            :if={editable?(@draft)}
            id="rotate-right"
            phx-click="rotate"
            phx-value-degrees="90"
          >
            <.icon name="hero-arrow-uturn-right" /> Rotate right
          </.button>
          <.button :if={editable?(@draft)} id="redo-edits" phx-click="redo_edits">
            Redo edit
          </.button>
          <.button
            :if={Drafts.deletable?(@draft)}
            id="delete-draft"
            phx-click="delete"
            data-confirm="Delete this draft and its photos?"
          >
            Delete
          </.button>
          <.button navigate={~p"/drafts"}>
            <.icon name="hero-arrow-left" />
          </.button>
        </:actions>
      </.header>

      <div
        :for={photo <- Enum.take(@draft.photos, 1)}
        id={"photo-#{photo.id}"}
        class="grid grid-cols-2 gap-4"
      >
        <%= if photo.edited_path do %>
          <button
            type="button"
            id={"photo-#{photo.id}-original"}
            phx-click="choose_edit"
            phx-value-id={photo.id}
            phx-value-use_edited="false"
            aria-pressed={to_string(photo.use_edited == false)}
            disabled={approved?(@draft)}
            class={[
              "rounded-xl border border-base-300 p-2 text-left transition enabled:hover:border-primary",
              photo.use_edited == false && "ring-2 ring-primary"
            ]}
          >
            <img
              src={~p"/photos/#{photo}/original"}
              alt={"Original #{photo.position}"}
              class="aspect-square w-full rounded-lg bg-base-200 object-contain"
            />
            <span class="mt-2 block text-sm">Original</span>
          </button>
          <button
            type="button"
            id={"photo-#{photo.id}-edited"}
            phx-click="choose_edit"
            phx-value-id={photo.id}
            phx-value-use_edited="true"
            aria-pressed={to_string(photo.use_edited == true)}
            disabled={approved?(@draft)}
            class={[
              "rounded-xl border border-base-300 p-2 text-left transition enabled:hover:border-primary",
              photo.use_edited == true && "ring-2 ring-primary"
            ]}
          >
            <img
              src={~p"/photos/#{photo}/edited?v=#{DateTime.to_unix(photo.updated_at, :microsecond)}"}
              alt={"Edited #{photo.position}"}
              class="aspect-square w-full rounded-lg bg-base-200 object-contain"
            />
            <span class="mt-2 block text-sm">Edited</span>
          </button>
        <% else %>
          <div id={"photo-#{photo.id}-original"}>
            <img
              src={~p"/photos/#{photo}/original"}
              alt={"Original #{photo.position}"}
              class="aspect-square w-full rounded-lg bg-base-200 object-contain"
            />
            <span class="mt-2 block text-sm">Original</span>
          </div>
          <div
            id={"photo-#{photo.id}-edited"}
            class="flex items-center justify-center gap-2 rounded-xl border border-dashed border-base-300"
          >
            <.icon name="hero-arrow-path" class="size-4 motion-safe:animate-spin" />
            <span class="text-sm">Editing</span>
          </div>
        <% end %>
      </div>

      <Description.section
        :if={@draft.photos != []}
        draft={@draft}
        form={@description_form}
        canned={@canned}
        locked={approved?(@draft)}
      />
    </Layouts.app>
    """
  end

  @impl true
  def mount(:not_mounted_at_router, session, socket), do: mount(session, session, socket)

  def mount(%{"id" => id}, _session, socket) do
    draft = Drafts.get_draft!(id)

    if connected?(socket) do
      Phoenix.PubSub.subscribe(Flipper.PubSub, "draft:#{draft.id}")
    end

    {:ok,
     socket
     |> assign(:page_title, "Show Draft")
     |> assign(:canned, Descriptions.list_canned())
     |> assign(:edit_form, nil)
     |> assign_draft(draft)}
  end

  @impl true
  def handle_event("pick_description", %{"draft" => %{"canned_description_id" => id}}, socket)
      when id != "" do
    case Descriptions.pick(socket.assigns.draft, id) do
      {:ok, _draft} ->
        {:noreply, reload(socket)}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not change the description.")}
    end
  end

  def handle_event("pick_description", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_event("edit", _params, socket) do
    {:noreply, assign(socket, :edit_form, edit_form(Sending.change(socket.assigns.draft)))}
  end

  def handle_event("cancel_edit", _params, socket),
    do: {:noreply, assign(socket, :edit_form, nil)}

  def handle_event("validate_edit", %{"edit" => params}, socket) do
    changeset = Sending.change(socket.assigns.draft, params)
    {:noreply, assign(socket, :edit_form, edit_form(%{changeset | action: :validate}))}
  end

  def handle_event("save_edit", %{"edit" => params}, socket) do
    case Sending.update(socket.assigns.draft.id, params) do
      {:ok, _draft} ->
        {:noreply, socket |> assign(:edit_form, nil) |> reload()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :edit_form, edit_form(changeset))}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "This draft can't be edited right now.")}
    end
  end

  def handle_event(event, _params, socket) when event in ["send", "send_again"] do
    id = socket.assigns.draft.id

    result =
      if event == "send", do: Sending.send_to_nifty(id), else: Sending.send_again(id)

    case result do
      {:ok, _draft} -> {:noreply, reload(socket)}
      {:error, reason} -> {:noreply, put_flash(socket, :error, send_error(reason))}
    end
  end

  def handle_event("delete", _params, socket) do
    case Drafts.delete_drafts([socket.assigns.draft.id]) do
      1 -> {:noreply, leave(socket, "Draft deleted.")}
      0 -> {:noreply, put_flash(socket, :error, "This draft can't be deleted right now.")}
    end
  end

  @impl true
  def handle_event("retry_title", _params, socket) do
    case Titles.retry(socket.assigns.draft.id) do
      :ok -> {:noreply, reload(socket)}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Could not retry the title.")}
    end
  end

  @impl true
  def handle_event("retry_description", _params, socket) do
    case Descriptions.retry(socket.assigns.draft) do
      {:ok, _draft} ->
        {:noreply, reload(socket)}

      {:error, :job_already_queued} ->
        {:noreply, put_flash(socket, :error, "The last attempt is still finishing. Try again.")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Nothing to retry.")}
    end
  end

  @impl true
  def handle_event("redo_edits", _params, socket) do
    case Photos.redo_edits(socket.assigns.draft) do
      {:ok, draft} ->
        {:noreply, assign_draft(socket, Drafts.get_draft!(draft.id))}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not redo the edit.")}
    end
  end

  @impl true
  def handle_event("brighten", %{"direction" => direction}, socket)
      when direction in ["-1", "1"] do
    case Photos.brighten_edit(socket.assigns.draft, String.to_integer(direction)) do
      :ok -> {:noreply, reload(socket)}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Could not change brightness.")}
    end
  end

  @impl true
  def handle_event("rotate", %{"degrees" => degrees}, socket) when degrees in ["90", "270"] do
    case Photos.rotate_edit(socket.assigns.draft, String.to_integer(degrees)) do
      :ok -> {:noreply, reload(socket)}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Could not rotate the edit.")}
    end
  end

  @impl true
  def handle_event("choose_edit", %{"id" => id, "use_edited" => choice}, socket)
      when choice in ["true", "false"] do
    draft = socket.assigns.draft

    case Enum.find(draft.photos, &(to_string(&1.id) == id)) do
      nil -> {:noreply, put_flash(socket, :error, "Photo not found.")}
      photo -> save_choice(socket, draft, photo, choice == "true")
    end
  end

  defp edit_form(changeset), do: to_form(changeset, as: :edit)

  defp send_error(:incomplete), do: "Fill in what's missing first."
  defp send_error(:photo_count), do: "Nifty takes 1 to 24 photos."
  defp send_error(_reason), do: "Could not send the draft."

  defp editable?(%{photos: [first | _]} = draft) do
    is_binary(first.edited_path) and not approved?(draft)
  end

  defp editable?(_draft), do: false

  defp brightness(%{photos: [first | _]}), do: first.brightness_percent

  defp approved?(draft), do: draft.state in @photo_locked

  defp heading(%{title: title}) when title not in [nil, ""], do: title
  defp heading(draft), do: "Draft #{draft.id}"

  defp assign_draft(socket, draft) do
    form = to_form(%{"canned_description_id" => draft.canned_description_id}, as: :draft)

    socket
    |> assign(:description_form, form)
    |> assign(:draft, draft)
  end

  defp reload(socket), do: assign_draft(socket, Drafts.get_draft!(socket.assigns.draft.id))

  defp save_choice(socket, draft, photo, use_edited) do
    case Photos.choose_edit(photo, use_edited) do
      {:ok, _photo} ->
        {:noreply, assign_draft(socket, Drafts.get_draft!(draft.id))}

      {:error, :not_edited} ->
        {:noreply, put_flash(socket, :error, "That photo is still editing.")}

      {:error, :no_description} ->
        {:noreply, put_flash(socket, :error, "Choose a description first.")}

      {:error, :personalizing} ->
        {:noreply, put_flash(socket, :error, "Still personalizing the description.")}

      {:error, :invalid_transition} ->
        {:noreply, put_flash(socket, :error, "That choice is already approved.")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not save the choice.")}
    end
  end

  @impl true
  def handle_info({:draft_changed, id}, socket) do
    case Drafts.get_draft(id) do
      nil -> {:noreply, leave(socket, "Draft deleted.")}
      draft -> {:noreply, assign_draft(socket, draft)}
    end
  end

  # On `/`, AutoLive replaces this page with the next decision.
  defp leave(%{parent_pid: nil} = socket, message),
    do: socket |> put_flash(:info, message) |> push_navigate(to: ~p"/drafts")

  defp leave(socket, _message), do: socket
end
