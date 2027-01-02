defmodule FlipperWeb.DraftLive.Listing do
  @moduledoc """
  A draft's marketplace details on its page: its categories and shipping policy, which a
  person can change, and the fields Claude filled.
  """

  use FlipperWeb, :html

  @fields [
    {"ebay", "eBay category", :ebay_category_id, :ebay_category},
    {"poshmark", "Poshmark category", :poshmark_category_id, :poshmark_category},
    {"shipping", "Shipping policy", :shipping_policy_id, :shipping_policy}
  ]

  attr :draft, Flipper.Drafts.Draft, required: true
  attr :locked, :boolean, default: false

  def section(assigns) do
    assigns = assign(assigns, fields: @fields, shown: shown(assigns.draft))

    ~H"""
    <section id="listing" class="mt-8 space-y-3 rounded-xl border border-base-300 p-4">
      <h2 class="text-lg font-semibold">Listing</h2>
      <p :if={filling?(@draft)} id="listing-status" class="flex items-center gap-2 text-sm">
        <.icon name="hero-arrow-path" class="size-4 motion-safe:animate-spin" /> Choosing categories
      </p>
      <div :if={@draft.listing_error} class="flex items-center gap-4">
        <p id="listing-error" class="text-sm text-error">{@draft.listing_error}</p>
        <.button :if={not @locked} id="retry-listing" phx-click="retry_listing">Retry</.button>
      </div>
      <.form :if={not @locked} for={%{}} as={:listing} id="listing-form" phx-change="pick_listing">
        <.input
          :for={{key, label, id_field, _name} <- @fields}
          :if={(@draft.listing_choices || %{})[key]}
          type="select"
          id={"listing-#{key}"}
          name={"listing[#{key}]"}
          label={label}
          value={Map.fetch!(@draft, id_field)}
          options={Enum.map(@draft.listing_choices[key], fn [id, name] -> {name, id} end)}
        />
      </.form>
      <dl class="text-sm">
        <div :for={{label, value} <- rows(@draft, @locked) ++ @shown}>
          <dt class="inline font-semibold">{label}:</dt>
          <dd class="inline">{value}</dd>
        </div>
      </dl>
      <p :if={@draft.nifty_item_id && @draft.ebay_category} id="nifty-category" class="text-sm">
        In Nifty, set the top Category to {@draft.ebay_category}.
      </p>
    </section>
    """
  end

  defp filling?(draft),
    do:
      is_binary(draft.ebay_category_guess) and is_nil(draft.listing_attributes) and
        is_nil(draft.listing_error)

  defp rows(_draft, false), do: []

  defp rows(draft, true) do
    for {_key, label, _id, name} <- @fields, value = Map.fetch!(draft, name), do: {label, value}
  end

  defp shown(%{listing_attributes: %{} = attributes}) do
    for {market, marketplace} <- [{"ebay", "eBay"}, {"poshmark", "Poshmark"}],
        [name, value] <- attributes[market]["shown"],
        do: {"#{marketplace} #{name}", value}
  end

  defp shown(_draft), do: []
end
