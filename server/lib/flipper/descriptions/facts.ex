defmodule Flipper.Descriptions.Facts do
  @moduledoc """
  What Claude is told about a draft, as `{label, value}`, leaving out what's missing. A
  phone draft's facts are its title and its note. An eBay draft's come from its snapshot:
  the title, the condition eBay shows as selected, the category, and the filled required
  item specifics.
  """

  import Ecto.Query

  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Snapshot
  alias Flipper.Photos.Photo
  alias Flipper.Repo

  @note_label "The human listing expert wrote this note"
  @note_rule "The human listing expert held the item and wrote the note about it. Trust the " <>
               "note over what the photos suggest, and follow any category or other direction " <>
               "it gives. Never put the SKU, price, or bin numbers in what you write."

  @doc """
  The facts for choosing a canned description.
  """
  def choose(%Draft{folder: folder} = draft) when is_binary(folder), do: phone(draft)

  def choose(%Draft{} = draft) do
    modules = modules(draft)
    present([{"Title", draft.title}, {"Condition", condition(modules)}])
  end

  @doc """
  The facts for personalizing it.
  """
  def personalize(%Draft{folder: folder} = draft) when is_binary(folder), do: phone(draft)

  def personalize(%Draft{} = draft) do
    modules = modules(draft)

    present(
      [
        {"Title", draft.title},
        {"Condition", condition(modules)},
        {"Category", get_in(modules, ["CATEGORY", "primaryCategory", "value"])}
      ] ++ required_specifics(modules)
    )
  end

  @doc """
  What a phone draft's note says of the item. Its SKU and price are left out.
  """
  def note(draft_id) do
    note = Repo.one!(from p in Photo, where: p.draft_id == ^draft_id and p.has_note)

    present([
      {@note_label, note.note_text && ~s("#{note.note_text}")},
      {"Condition", note.note_condition}
    ])
  end

  @doc """
  What every prompt is told when the facts hold a note, or else nil.
  """
  def note_rule(facts), do: if(List.keymember?(facts, @note_label, 0), do: @note_rule)

  defp phone(draft), do: present([{"Title", draft.title}]) ++ note(draft.id)

  defp modules(%Draft{id: id}) do
    case Repo.get_by(Snapshot, draft_id: id) do
      %Snapshot{modules: modules} -> modules
      nil -> %{}
    end
  end

  # The label of the condition eBay shows as selected, such as New or Pre-owned.
  defp condition(%{"CONDITION" => module}) do
    with %{"value" => value, "options" => options} <- condition_field(module),
         %{"label" => %{"textSpans" => [%{"text" => text} | _]}} <-
           Enum.find(options, &(&1["value"] == value)) do
      String.trim(text)
    else
      _ -> nil
    end
  end

  defp condition(_modules), do: nil

  defp condition_field(module) do
    Enum.find_value(module, fn
      {_key, %{"name" => "condition"} = field} -> field
      _ -> nil
    end)
  end

  defp required_specifics(%{"ATTRIBUTES" => %{"attributeList" => specifics}})
       when is_list(specifics) do
    for %{"name" => "attributes." <> label} = specific <- specifics,
        "REQUIRED" in List.wrap(specific["groups"]),
        value = text(specific["value"]),
        do: {label, value}
  end

  defp required_specifics(_modules), do: []

  defp text(value) do
    case value |> List.wrap() |> Enum.reject(&(&1 in [nil, ""])) do
      [] -> nil
      values -> Enum.join(values, ", ")
    end
  end

  defp present(facts), do: Enum.reject(facts, fn {_label, value} -> value in [nil, ""] end)
end
