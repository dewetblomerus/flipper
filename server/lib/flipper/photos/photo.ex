defmodule Flipper.Photos.Photo do
  use Ecto.Schema
  import Ecto.Changeset

  schema "photos" do
    belongs_to :draft, Flipper.Drafts.Draft
    field :position, :integer
    field :captured_at, :utc_datetime_usec
    field :original_path, :string
    field :original_content_type, :string
    field :has_note, :boolean
    field :note_text, :string
    field :note_sku, :string
    field :note_price, :decimal
    field :note_condition, :string
    field :classification_error, :string

    timestamps(type: :utc_datetime_usec)
  end

  @doc """
  A photo in the uploads inbox, which has no draft.
  """
  def upload_changeset(photo, attrs) do
    photo
    |> cast(attrs, [:original_path, :original_content_type, :captured_at])
    |> validate_required([:original_path, :original_content_type])
    |> check_constraint(:position, name: :photos_draft_position)
  end
end
