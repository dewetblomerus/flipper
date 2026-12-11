defmodule Flipper.Prompts.Prompt do
  use Ecto.Schema
  import Ecto.Changeset

  schema "prompts" do
    field :slug, :string
    field :body, :string

    timestamps(type: :utc_datetime_usec)
  end

  @doc """
  The slug is set on create only.
  """
  def create_changeset(prompt, attrs) do
    prompt
    |> cast(attrs, [:slug])
    |> changeset(attrs)
    |> validate_required([:slug])
    |> unique_constraint(:slug)
  end

  def changeset(prompt, attrs) do
    prompt
    |> cast(attrs, [:body])
    |> update_change(:body, &Flipper.Seeds.unix_newlines/1)
    |> validate_required([:body])
  end
end
