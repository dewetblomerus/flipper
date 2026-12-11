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
    |> update_change(:body, &Flipper.Seeds.unix_newlines/1)
    |> update_change(:personalize_prompt, &Flipper.Seeds.unix_newlines/1)
    |> validate_required([:title, :body])
    |> unique_constraint(:title)
  end
end
