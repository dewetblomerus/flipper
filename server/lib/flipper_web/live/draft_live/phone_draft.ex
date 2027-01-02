defmodule FlipperWeb.DraftLive.PhoneDraft do
  @moduledoc """
  A draft's page: its title, note, item photos, and
  description, which a person reviews, edits, and sends to Nifty.
  """

  use FlipperWeb, :html

  alias Flipper.Drafts
  alias Flipper.Drafts.Condition
  alias Flipper.Drafts.Sending
  alias Flipper.Photos
  alias FlipperWeb.DraftLive.Description
  alias FlipperWeb.DraftLive.Listing

  attr :draft, Flipper.Drafts.Draft, required: true
  attr :flash, :map, required: true
  attr :form, Phoenix.HTML.Form, required: true
  attr :canned, :list, required: true
  attr :edit_form, Phoenix.HTML.Form, default: nil, doc: "set while a person edits"
  attr :edit_focus, :atom, default: nil, doc: "the field focused when the edit form opens"

  def page(assigns) do
    {notes, items} = Enum.split_with(assigns.draft.photos, & &1.has_note)

    assigns =
      assign(assigns,
        notes: notes,
        items: Enum.filter(items, &show?(assigns.draft, &1)),
        missing: Sending.missing(assigns.draft)
      )

    ~H"""
    <Layouts.app flash={@flash} width="max-w-5xl">
      <.header>
        {@draft.title || "Draft #{@draft.id}"}
        <:actions>
          <.button
            :if={@draft.state == "titled" and is_nil(@edit_form)}
            id="edit-draft"
            phx-click="edit"
            disabled={Sending.writing?(@draft)}
          >
            Edit
          </.button>
          <.button
            :if={@draft.state == "titled" and is_nil(@edit_form) and not Sending.unanswered?(@draft)}
            id="send-to-nifty"
            phx-click="send"
            phx-disable-with="Sending..."
            variant="primary"
            disabled={@missing != []}
          >
            Send to Nifty
          </.button>
          <.button
            :if={@draft.state == "titled" and is_nil(@edit_form) and Sending.unanswered?(@draft)}
            id="send-again"
            phx-click="send_again"
            phx-disable-with="Sending..."
            disabled={@missing != []}
          >
            Not in Nifty, send again
          </.button>
          <.button
            :if={Drafts.deletable?(@draft) and is_nil(@edit_form)}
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

      <p
        :if={@draft.state == "grouped" and is_nil(@draft.title_error)}
        id="title-status"
        class="flex items-center gap-2 text-sm"
      >
        <.icon name="hero-arrow-path" class="size-4 motion-safe:animate-spin" /> Writing title
      </p>
      <div :if={@draft.title_error} class="flex items-center gap-4">
        <p id="title-error" class="text-error">Writing the title failed: {@draft.title_error}</p>
        <.button id="retry-title" phx-click="retry_title">Retry</.button>
      </div>

      <p :if={@draft.state == "sending"} id="sending" class="flex items-center gap-2 text-sm">
        <.icon name="hero-arrow-path" class="size-4 motion-safe:animate-spin" /> Sending to Nifty
      </p>
      <p :if={@draft.nifty_error} id="nifty-error" class="text-error">
        Sending to Nifty failed: {@draft.nifty_error}
      </p>
      <p :if={@draft.nifty_item_id} class="text-sm">
        <a
          id="nifty-item"
          href={"https://app.nifty.ai/inventory/edit/#{@draft.nifty_item_id}"}
          target="_blank"
          rel="noopener"
          class="link"
        >
          Open in Nifty
        </a>
      </p>
      <p :if={@draft.state == "titled" and @missing != []} id="missing" class="text-warning">
        Missing: {Enum.join(@missing, ", ")}.
      </p>

      <.form
        :if={@edit_form}
        for={@edit_form}
        id="edit-form"
        phx-change="validate_edit"
        phx-submit="save_edit"
      >
        <.input
          field={@edit_form[:title]}
          type="text"
          label="Title"
          maxlength="80"
          required
          phx-mounted={focus(@edit_focus, :title)}
        />
        <.input
          field={@edit_form[:description]}
          type="textarea"
          label="Description"
          rows="10"
          maxlength="1500"
          required
          phx-mounted={focus(@edit_focus, :description)}
        />
        <.input
          field={@edit_form[:price]}
          type="number"
          label="Price"
          step="0.01"
          min="0.01"
          required
          phx-mounted={focus(@edit_focus, :price)}
        />
        <.input
          field={@edit_form[:sku]}
          type="text"
          label="SKU"
          maxlength="50"
          required
          phx-mounted={focus(@edit_focus, :sku)}
        />
        <.input
          field={@edit_form[:condition]}
          type="select"
          label="Condition"
          prompt="Choose a condition"
          options={Condition.options()}
          required
          phx-mounted={focus(@edit_focus, :condition)}
        />
        <footer>
          <.button variant="primary" phx-disable-with="Saving...">Save</.button>
          <button type="button" id="cancel-edit" phx-click="cancel_edit" class="btn btn-ghost">
            Cancel
          </button>
        </footer>
      </.form>

      <dl :if={is_nil(@edit_form)} id="listing-details" class="text-sm">
        <div :for={{label, value} <- details(@draft)}>
          <dt class="inline font-semibold">{label}:</dt>
          <dd class="inline">{value}</dd>
        </div>
      </dl>

      <section
        :for={note <- @notes}
        id="note"
        class="flex gap-4 rounded-xl border border-base-300 p-4"
      >
        <img
          :if={show?(@draft, note)}
          src={~p"/photos/#{note}/original"}
          alt="Sticky note"
          class="w-32 self-start rounded-lg"
        />
        <div class="space-y-2 text-sm">
          <p class="whitespace-pre-line">{note.note_text}</p>
          <p :if={note.note_condition}>Condition on the note: {note.note_condition}</p>
        </div>
      </section>

      <p :if={@draft.state == "sent" and @items == []} id="photos-deleted" class="text-sm">
        Photos deleted.
      </p>

      <div id="item-photos" class="grid grid-cols-2 gap-4 sm:grid-cols-3">
        <img
          :for={photo <- @items}
          id={"photo-#{photo.id}"}
          src={~p"/photos/#{photo}/original"}
          alt={"Photo #{photo.position}"}
          loading="lazy"
          class="aspect-square w-full rounded-lg bg-base-200 object-contain"
        />
      </div>

      <Listing.section
        :if={@draft.state != "grouped" and is_nil(@edit_form)}
        draft={@draft}
        locked={@draft.state != "titled"}
      />

      <Description.section
        :if={@draft.state != "grouped" and is_nil(@edit_form)}
        draft={@draft}
        form={@form}
        canned={@canned}
        locked={@draft.state != "titled"}
      />
    </Layouts.app>
    """
  end

  defp focus(field, field), do: JS.focus()
  defp focus(_focused, _field), do: nil

  # A sent draft's photos are deleted in time.
  defp show?(%{state: "sent"}, photo), do: Photos.stored?(photo)
  defp show?(_draft, _photo), do: true

  defp details(draft) do
    [
      {"SKU", draft.sku},
      {"Price", draft.price && dollars(draft.price)},
      {"Condition", Condition.label(draft.condition)}
    ]
    |> Enum.filter(fn {_label, value} -> value end)
  end

  defp dollars(price), do: "$" <> (price |> Decimal.round(2) |> Decimal.to_string(:normal))
end
