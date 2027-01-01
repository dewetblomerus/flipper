defmodule Flipper.Prompts do
  @moduledoc """
  The prompts Claude is given, edited on /prompts. The app reads each by slug.
  """

  import Ecto.Query

  alias Flipper.Prompts.Prompt
  alias Flipper.Repo
  alias Flipper.Seeds

  @descriptions %{
    "classification" => "Chooses the canned description that fits an item best.",
    "personalization" => "Writes the sentences that help buyers find an item.",
    "sticky_note" => "Tells sticky-note photos from item photos, and reads the note.",
    "title" => "Writes a listing title from an item's photos and note."
  }
  @slugs Map.keys(@descriptions)

  def slugs, do: @slugs

  @doc """
  What the prompt does, or nil for a slug the app doesn't read.
  """
  def description(slug), do: @descriptions[slug]

  def list, do: Repo.all(from p in Prompt, order_by: p.slug)

  def get!(id), do: Repo.get!(Prompt, id)

  def body(slug) do
    case Repo.get_by(Prompt, slug: slug) do
      %Prompt{body: body} -> {:ok, body}
      nil -> {:error, "the #{slug} prompt is missing"}
    end
  end

  @doc """
  The first slug the app needs that has no prompt, or nil.
  """
  def missing do
    present = Repo.all(from p in Prompt, where: p.slug in @slugs, select: p.slug)
    Enum.find(@slugs, &(&1 not in present))
  end

  def change(%Prompt{id: nil} = prompt, attrs), do: Prompt.create_changeset(prompt, attrs)
  def change(%Prompt{} = prompt, attrs), do: Prompt.changeset(prompt, attrs)

  def create(attrs) do
    %Prompt{}
    |> Prompt.create_changeset(attrs)
    |> Repo.insert()
    |> Seeds.written(:prompts)
  end

  def update(%Prompt{} = prompt, attrs) do
    prompt
    |> Prompt.changeset(attrs)
    |> Repo.update()
    |> Seeds.written(:prompts)
  end
end
