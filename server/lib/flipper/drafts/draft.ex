defmodule Flipper.Drafts.Draft do
  use Ecto.Schema

  # Every state, the least far along first.
  @states ~w(started awaiting_sku grouped titled sending photos_taken
             photo_edits_drafted photo_edits_approved finished)

  schema "drafts" do
    field :ebay_draft_id, :string
    field :title, :string
    field :title_error, :string
    # Names the photo folder of a draft made from phone photos. A UUIDv7, so it dates itself.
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
    field :listed_at, :utc_datetime_usec
    field :description, :string
    field :description_error, :string
    field :personalization, :string
    field :personalization_error, :string
    belongs_to :canned_description, Flipper.Descriptions.CannedDescription
    has_many :photos, Flipper.Photos.Photo

    timestamps(type: :utc_datetime_usec)
  end

  def states, do: @states
end
