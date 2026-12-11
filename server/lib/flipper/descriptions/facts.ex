defmodule Flipper.Descriptions.Facts do
  @moduledoc """
  What Claude is told about a draft, read from its snapshot: the condition eBay shows as
  selected, the category, and the filled required item specifics.
  """

  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Snapshot
  alias Flipper.Repo

  @doc """
  The title and the selected condition, as `{label, value}`, leaving out what's missing.
  """
  def choose(%Draft{} = draft) do
    modules = modules(draft)
    present([{"Title", draft.title}, {"Condition", condition(modules)}])
  end

  @doc """
  The title, condition, category, and each filled required item specific.
  """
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
