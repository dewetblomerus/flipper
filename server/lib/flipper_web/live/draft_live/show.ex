defmodule FlipperWeb.DraftLive.Show do
  use FlipperWeb, :live_view

  alias Flipper.Descriptions
  alias Flipper.Drafts
  alias Flipper.Drafts.Sending
  alias Flipper.Drafts.Titles
  alias Flipper.Listings
  alias FlipperWeb.DraftLive.PhoneDraft

  @impl true
  def render(assigns) do
    ~H"""
    <PhoneDraft.page
      draft={@draft}
      flash={@flash}
      form={@description_form}
      canned={@canned}
      edit_form={@edit_form}
      edit_focus={@edit_focus}
    />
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
     |> assign(:edit_focus, nil)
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
  def handle_event("pick_listing", %{"_target" => ["listing", key], "listing" => params}, socket) do
    id = socket.assigns.draft.id

    result =
      if key == "shipping",
        do: Listings.pick_shipping(id, params[key]),
        else: Listings.pick_category(id, key, params[key])

    case result do
      {:ok, _draft} -> {:noreply, reload(socket)}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Could not change that.")}
    end
  end

  def handle_event("retry_listing", _params, socket) do
    case Listings.retry(socket.assigns.draft.id) do
      {:ok, _draft} -> {:noreply, reload(socket)}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Nothing to retry.")}
    end
  end

  @impl true
  def handle_event("edit", _params, socket) do
    draft = socket.assigns.draft
    blank = Sending.blank_fields(draft)
    # Sent as blank params, so the form shows their errors before a person types.
    changeset = Sending.change(draft, Map.new(blank, &{Atom.to_string(&1), ""}))

    {:noreply,
     socket
     |> assign(:edit_focus, List.first(blank))
     |> assign(:edit_form, edit_form(%{changeset | action: :validate}))}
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

  defp edit_form(changeset), do: to_form(changeset, as: :edit)

  defp send_error(:incomplete), do: "Fill in what's missing first."
  defp send_error(:photo_count), do: "Nifty takes 1 to 24 photos."
  defp send_error(_reason), do: "Could not send the draft."

  defp assign_draft(socket, draft) do
    form = to_form(%{"canned_description_id" => draft.canned_description_id}, as: :draft)

    socket
    |> assign(:description_form, form)
    |> assign(:draft, draft)
  end

  defp reload(socket), do: assign_draft(socket, Drafts.get_draft!(socket.assigns.draft.id))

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
