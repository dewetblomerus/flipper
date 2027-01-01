defmodule FlipperWeb.DraftLive.PhoneDraft do
  @moduledoc """
  The page of a draft made from phone photos: its title, note, item photos, and
  description.
  """

  use FlipperWeb, :html

  alias FlipperWeb.DraftLive.Description

  attr :draft, Flipper.Drafts.Draft, required: true
  attr :flash, :map, required: true
  attr :form, Phoenix.HTML.Form, required: true
  attr :canned, :list, required: true

  def page(assigns) do
    {notes, items} = Enum.split_with(assigns.draft.photos, & &1.has_note)
    assigns = assign(assigns, notes: notes, items: items)

    ~H"""
    <Layouts.app flash={@flash} width="max-w-5xl">
      <.header>
        {@draft.title || "Draft #{@draft.id}"}
        <:actions>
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

      <section
        :for={note <- @notes}
        id="note"
        class="flex gap-4 rounded-xl border border-base-300 p-4"
      >
        <img src={~p"/photos/#{note}/original"} alt="Sticky note" class="w-32 self-start rounded-lg" />
        <div class="space-y-2 text-sm">
          <p class="whitespace-pre-line">{note.note_text}</p>
          <dl>
            <div :for={{label, value} <- details(@draft, note)}>
              <dt class="inline font-semibold">{label}:</dt>
              <dd class="inline">{value}</dd>
            </div>
          </dl>
        </div>
      </section>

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

      <Description.section
        :if={@draft.state != "grouped"}
        draft={@draft}
        form={@form}
        canned={@canned}
      />
    </Layouts.app>
    """
  end

  defp details(draft, note) do
    [
      {"SKU", draft.sku},
      {"Price", note.note_price && dollars(note.note_price)},
      {"Condition", note.note_condition}
    ]
    |> Enum.filter(fn {_label, value} -> value end)
  end

  defp dollars(price), do: "$" <> (price |> Decimal.round(2) |> Decimal.to_string(:normal))
end
