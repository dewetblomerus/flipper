defmodule Flipper.Drafts.Draft do
  use Ecto.Schema

  # Every state, the least far along first.
  @states ~w(grouped titled sending sent)

  schema "drafts" do
    field :title, :string
    field :title_error, :string
    # Names the draft's photo folder. A UUIDv7, so it dates itself.
    field :folder, :string
    field :sku, :string
    field :state, :string
    field :price, :decimal
    # One of `Flipper.Drafts.Condition.values/0`.
    field :condition, :string
    field :nifty_item_id, :string
    field :nifty_error, :string
    field :nifty_create_started_at, :utc_datetime_usec
    field :nifty_sent_at, :utc_datetime_usec
    field :description, :string
    field :description_error, :string
    field :personalization, :string
    field :personalization_error, :string
    field :ebay_category_guess, :string
    field :poshmark_category_guess, :string
    field :ebay_category_id, :string
    field :ebay_category, :string
    field :poshmark_category_id, :string
    field :poshmark_category, :string
    field :shipping_policy_id, :string
    field :shipping_policy, :string
    # What the dropdowns offer: `"ebay"`, `"poshmark"`, and `"shipping"`, as `[id, name]`.
    field :listing_choices, :map
    # Nifty attribute edits, by listing. Nil until filled.
    field :listing_attributes, :map
    field :listing_error, :string
    belongs_to :canned_description, Flipper.Descriptions.CannedDescription
    has_many :photos, Flipper.Photos.Photo

    timestamps(type: :utc_datetime_usec)
  end

  def states, do: @states
end
