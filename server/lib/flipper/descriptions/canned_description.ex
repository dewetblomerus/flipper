defmodule Flipper.Descriptions.CannedDescription do
  use Ecto.Schema
  import Ecto.Changeset

  schema "canned_descriptions" do
    field :title, :string
    field :body, :string
    field :personalize_prompt, :string

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(canned, attrs) do
    canned
    |> cast(attrs, [:title, :body, :personalize_prompt])
    |> validate_required([:title, :body])
    |> unique_constraint(:title)
  end
end
