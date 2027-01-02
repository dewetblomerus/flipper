defmodule Flipper.Listings.Attributes do
  @moduledoc """
  Turns the attributes Nifty lists for the chosen categories into questions for Claude, and
  the answers into `edit_item` attribute entries. Some have a fixed answer. Sizes are left
  blank for a person.
  """

  @return_policy "Returns Accepted,Buyer,30 Days,Money Back,Int"
  @fixed %{
    "Allow best offers?" => "No",
    "Irregular package" => "No",
    "Payment policy" => "eBay Payments",
    "Return policy" => @return_policy
  }
  @shipping "Shipping policy"
  @markets ["ebay", "poshmark"]

  @doc """
  `attributes` is each market's list, and `policies` the eBay policy attributes. Returns
  `:questions`, a JSON schema property for each, with what `fill/3` needs.
  """
  def plan(attributes, policies) do
    required =
      for market <- @markets,
          %{"required" => true} = attribute <- attributes[market],
          not size?(attribute),
          do: {market, with_members(attribute, policies)}

    asked =
      for {market, %{"name" => name} = attribute} <- required,
          not is_map_key(@fixed, name),
          property = property(attribute),
          do: {key(market, name), property}

    %{required: required, questions: asked}
  end

  @doc """
  Returns the attribute edits, by market, and the shipping policy. A person's earlier pick
  of policy stays.
  """
  def fill(%{required: required}, answer, picked_id) do
    shipping = Enum.find_value(required, [], &shipping_members/1)
    chosen = Enum.find(shipping, &(&1["externalId"] == picked_id))
    chosen = chosen || Enum.find(shipping, &(&1["name"] == answer[key("ebay", @shipping)]))

    case chosen do
      nil ->
        {:error, "no shipping policy was chosen"}

      %{"externalId" => id, "name" => name} ->
        {:ok,
         %{
           attributes: entries(required, answer),
           shipping_policy_id: id,
           shipping_policy: name,
           shipping_choices: Enum.map(shipping, &[&1["externalId"], &1["name"]])
         }}
    end
  end

  @doc """
  The `edit_item` entry that sets the shipping policy.
  """
  def shipping_entry(attribute_id, policy_id, name),
    do:
      enum_entry(attribute_id, %{"type" => "dynamic", "externalId" => policy_id, "name" => name})

  # "Size", "Size type", "US Shoe Size", and the like.
  defp size?(%{"name" => name}), do: name =~ ~r/\bsize\b/i

  defp shipping_members({"ebay", %{"name" => @shipping, "members" => members}}), do: members
  defp shipping_members(_attribute), do: nil

  # Policies come with their members only from the account.
  defp with_members(%{"id" => id} = attribute, policies) do
    case Enum.find(policies, &(&1["id"] == id)) do
      %{"members" => [_ | _] = members} -> %{attribute | "members" => members}
      _ -> attribute
    end
  end

  # `fixed` entries are known to be valid. `guessed` ones are Claude's, sent apart, so one
  # Nifty refuses doesn't lose the rest.
  defp entries(required, answer) do
    Map.new(@markets, fn market ->
      entries =
        for {^market, attribute} <- required,
            name = attribute["name"],
            value = @fixed[name] || answer[key(market, name)],
            entry = entry(attribute, value),
            do: {kind(name), name, value, entry}

      {market,
       %{
         "shipping_id" => Enum.find_value(required, &shipping_id(&1, market)),
         "fixed" => for({:fixed, _, _, entry} <- entries, do: entry),
         "guessed" => for({:guessed, _, _, entry} <- entries, do: entry),
         "shown" => for({:guessed, name, value, _} <- entries, do: [name, to_string(value)])
       }}
    end)
  end

  defp shipping_id({market, %{"name" => @shipping, "id" => id}}, market), do: id
  defp shipping_id(_attribute, _market), do: nil

  defp kind(name) when is_map_key(@fixed, name), do: :fixed
  defp kind(@shipping), do: :shipping
  defp kind(_name), do: :guessed

  # The API limits a property name's characters and length.
  defp key(market, name),
    do: String.slice("#{market}.#{String.replace(name, ~r/[^a-zA-Z0-9]+/, "_")}", 0, 64)

  defp property(%{"type" => "numeric"}), do: %{type: "number"}

  defp property(%{"members" => [_ | _] = members} = attribute) do
    names = members |> Enum.map(& &1["name"]) |> Enum.uniq()

    # A scaled value, such as a size, has to be one on the list.
    if attribute["allowsCustomMembers"] && !Enum.any?(members, & &1["scaleId"]),
      do: %{type: "string", description: "One of: #{Enum.join(names, ", ")}, or another."},
      else: %{type: "string", enum: names}
  end

  # A long list, such as brands, comes without its members.
  defp property(%{"allowsCustomMembers" => true}), do: %{type: "string"}
  defp property(_attribute), do: nil

  defp entry(%{"type" => "numeric", "id" => id, "inputs" => [input | _]}, value)
       when is_number(value) do
    %{
      "type" => "numeric",
      "attributeId" => id,
      "inputs" => [%{"id" => input["id"], "value" => value}]
    }
  end

  defp entry(%{"id" => id} = attribute, value) when is_binary(value) and value != "" do
    case Enum.find(attribute["members"] || [], &(&1["name"] == value)) do
      %{"type" => "dynamic", "externalId" => external} ->
        shipping_entry(id, external, value)

      %{"id" => member} ->
        enum_entry(id, %{"type" => "predefined", "id" => member})

      nil ->
        if attribute["allowsCustomMembers"],
          do: enum_entry(id, %{"type" => "custom", "name" => value})
    end
  end

  defp entry(_attribute, _value), do: nil

  defp enum_entry(id, member), do: %{"type" => "enum", "attributeId" => id, "members" => [member]}
end
