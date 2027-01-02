defmodule Flipper.Listings.Attributes do
  @moduledoc """
  Turns the attributes Nifty lists for the chosen categories into questions for Claude, and
  the answers into `edit_item` attribute entries. Some have a fixed answer. Sizes, and lists
  Nifty leaves out, have their members loaded first.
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
  @unknown "Unknown"
  @blank "blank, fill in Nifty"

  @doc """
  `attributes` is each market's list, and `policies` the eBay policy attributes. Returns
  what's `:required`, and `:later`, the `{market, attribute}` pairs whose members are still
  to load.
  """
  def plan(attributes, policies) do
    required =
      for market <- @markets,
          %{"required" => true} = attribute <- attributes[market],
          do: {market, with_members(attribute, policies)}

    %{required: required, later: Enum.filter(required, &later?/1)}
  end

  @doc """
  The scale sizes are listed in: US where there is one. Nil for an unscaled attribute.
  """
  def scale(%{"scales" => [_ | _] = scales}) do
    Enum.find(scales, hd(scales), &(&1["name"] =~ ~r/\bUS\b/))["id"]
  end

  def scale(_attribute), do: nil

  @doc """
  Takes the loaded members of each `:later` attribute, in order. Returns the plan with
  `:questions`, a JSON schema property for each field. Claude may answer that it can't tell
  a loaded one.
  """
  def add_members(%{required: required, later: later} = plan, loaded) do
    loaded =
      Map.new(Enum.zip(later, loaded), fn {{market, attribute}, members} ->
        {{market, attribute["id"]}, members}
      end)

    asked =
      for {market, %{"name" => name} = attribute} <- required,
          not is_map_key(@fixed, name),
          members = Map.get(loaded, {market, attribute["id"]}, :own),
          attribute = on_scale(attribute, members),
          property = property(attribute),
          do: {{market, attribute}, {key(market, name), maybe_unknown(property, members)}}

    asked_attributes = Map.new(asked, fn {{market, a}, _} -> {{market, a["id"]}, a} end)

    required =
      Enum.map(required, fn {market, attribute} ->
        {market, Map.get(asked_attributes, {market, attribute["id"]}, attribute)}
      end)

    Map.merge(plan, %{required: required, questions: Enum.map(asked, &elem(&1, 1))})
  end

  defp on_scale(attribute, :own), do: attribute

  # A scaled value has to be a member of the scale, so free text is refused.
  defp on_scale(attribute, members) do
    case scale(attribute) do
      nil ->
        Map.put(attribute, "members", members)

      scale ->
        members = Enum.filter(members, &(&1["scaleId"] in [nil, scale]))
        Map.merge(attribute, %{"members" => members, "allowsCustomMembers" => false})
    end
  end

  defp maybe_unknown(property, :own), do: property

  defp maybe_unknown(%{enum: names} = property, _loaded),
    do: %{property | enum: names ++ [@unknown]}

  defp maybe_unknown(property, _loaded), do: property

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

  # "Size", "Size type", "US Shoe Size", and the like, and any list too long to come with
  # its attribute that takes no free text.
  defp later?({_market, %{"type" => "enum", "name" => name} = attribute}) do
    not is_map_key(attribute, "dynamicProvider") and not is_map_key(@fixed, name) and
      (name =~ ~r/\bsize\b/i or
         (attribute["members"] in [nil, []] and attribute["allowsCustomMembers"] != true))
  end

  defp later?(_required), do: false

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
      mine = for {^market, attribute} <- required, do: attribute
      selected = selected(mine, market, answer)

      entries =
        for %{"name" => name} = attribute <- mine, kind(name) != :shipping do
          value = @fixed[name] || answer[key(market, name)]
          {kind(name), name, value, allowed_entry(attribute, value, selected)}
        end

      {market,
       %{
         "shipping_id" => Enum.find_value(required, &shipping_id(&1, market)),
         "fixed" => for({:fixed, _, _, %{} = entry} <- entries, do: entry),
         "guessed" => for({:guessed, _, _, %{} = entry} <- entries, do: entry),
         "shown" => for({:guessed, name, value, entry} <- entries, do: shown(name, value, entry))
       }}
    end)
  end

  # The member ids answered, by attribute id.
  defp selected(attributes, market, answer) do
    for %{"id" => id, "name" => name, "members" => [_ | _] = members} <- attributes,
        %{"id" => member} <- [member(members, answer[key(market, name)])],
        into: %{},
        do: {id, member}
  end

  defp member(members, name), do: Enum.find(members, &(&1["name"] == name))

  defp allowed_entry(_attribute, @unknown, _selected), do: nil

  # A size can belong to one department or size type only.
  defp allowed_entry(attribute, value, selected) do
    rules = (member(attribute["members"] || [], value) || %{})["availableWhen"]
    if available?(rules, selected), do: entry(attribute, value)
  end

  # A rule on a field that wasn't answered is left to Nifty.
  defp available?(rules, selected) do
    case Enum.filter(rules || [], &is_map_key(selected, &1["attributeId"])) do
      [] ->
        true

      answered ->
        Enum.any?(answered, fn rule ->
          Enum.any?(rule["members"], &(&1["id"] == selected[rule["attributeId"]]))
        end)
    end
  end

  defp shown(name, _value, nil), do: [name, @blank]
  defp shown(name, value, _entry), do: [name, to_string(value)]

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

  defp entry(%{"type" => "numeric", "id" => id, "inputs" => [input | _]} = attribute, value)
       when is_number(value) do
    numeric = %{
      "type" => "numeric",
      "attributeId" => id,
      "inputs" => [%{"id" => input["id"], "value" => value}]
    }

    case scale(attribute) do
      nil -> numeric
      scale -> Map.put(numeric, "scaleId", scale)
    end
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
