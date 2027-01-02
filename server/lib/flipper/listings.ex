defmodule Flipper.Listings do
  @moduledoc """
  A draft's marketplace details: its eBay and Poshmark categories, shipping policy, and
  required attributes. The categories and policies come from Nifty, and Claude picks.
  """

  import Ecto.Query

  alias Flipper.Ai
  alias Flipper.Descriptions.Facts
  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Listings.Attributes
  alias Flipper.Nifty
  alias Flipper.Photos
  alias Flipper.Repo
  alias Flipper.Workers.FillListing

  # The trees Nifty searches, by the draft's fields.
  @markets %{
    "ebay" => {"eBay", :ebay_category_id, :ebay_category, :ebay_category_guess},
    "poshmark" =>
      {"Poshmark", :poshmark_category_id, :poshmark_category, :poshmark_category_guess}
  }

  @pick_rules "Choose the eBay and the Poshmark category that fit the item best."

  @fill_rules "Fill in the listing fields for this item. The shipping policy is " <>
                "USPS Ground $6.99. Choose another only when the note or photos make it " <>
                "certain that it applies, never on a guess about size or weight. An " <>
                "original price is the likely retail price when new, in whole dollars. " <>
                "Read sizes from the note, or from a tag, label, or box in the photos, " <>
                "and convert to the listed scale. Answer Unknown when none of them shows it."

  @doc """
  Queues the draft's listing details.
  """
  def enqueue(draft_id), do: Oban.insert(FillListing.new(%{draft_id: draft_id}))

  @doc """
  Picks what the draft still lacks. Returns `:ok` or `{:error, message}`.
  """
  def fill(draft_id) do
    case Repo.get!(Draft, draft_id) do
      %Draft{state: "titled", listing_attributes: nil, ebay_category_guess: guess} = draft
      when is_binary(guess) ->
        run(draft)

      %Draft{} ->
        :ok
    end
  end

  @doc """
  Saves a person's pick of category, and fills its attributes again.
  """
  def pick_category(draft_id, market, category_id) when is_map_key(@markets, market) do
    {_marketplace, id_field, name_field, _guess} = @markets[market]

    edit(draft_id, fn draft ->
      with {:ok, name} <- choice(draft, market, category_id) do
        changes = [
          {id_field, category_id},
          {name_field, name},
          listing_attributes: nil,
          listing_error: nil
        ]

        {:ok, _job} = enqueue(draft_id)
        {:ok, changes}
      end
    end)
  end

  @doc """
  Saves a person's pick of shipping policy.
  """
  def pick_shipping(draft_id, policy_id) do
    edit(draft_id, fn draft ->
      with {:ok, name} <- choice(draft, "shipping", policy_id),
           do: {:ok, shipping_policy_id: policy_id, shipping_policy: name}
    end)
  end

  @doc """
  Clears a failure and tries again.
  """
  def retry(draft_id) do
    edit(draft_id, fn
      %Draft{listing_error: error} when is_binary(error) ->
        {:ok, _job} = enqueue(draft_id)
        {:ok, listing_error: nil}

      _draft ->
        {:error, :nothing_to_retry}
    end)
  end

  def record_error(draft_id, reason) when is_binary(reason) do
    Repo.update_all(from(d in Draft, where: d.id == ^draft_id), set: [listing_error: reason])
    Drafts.broadcast_changed(draft_id)
  end

  @doc """
  Records an error on each draft waiting for its details with no job left to fill them.
  """
  def record_lost do
    queued =
      from j in Oban.Job,
        where: j.worker == ^inspect(FillListing),
        where: j.state in ["suspended", "scheduled", "available", "executing", "retryable"],
        where: fragment("(?->>'draft_id')::bigint", j.args) == parent_as(:draft).id

    from(d in Draft,
      as: :draft,
      where: d.state == "titled" and not is_nil(d.ebay_category_guess),
      where: is_nil(d.listing_attributes) and is_nil(d.listing_error),
      where: not exists(queued),
      select: d.id
    )
    |> Repo.all()
    |> Enum.each(&record_error(&1, "Choosing categories stopped before it finished"))
  end

  defp run(draft) do
    with {:ok, prompt_facts, photo} <- item(draft),
         {:ok, client} <- Nifty.connect(),
         {:ok, draft} <- categorize(client, draft, prompt_facts, photo),
         {:ok, attributes} <- attributes(client, draft),
         {:ok, policies} <- policies(client, attributes["ebay"]),
         {:ok, filled} <- ask(client, draft, attributes, policies, prompt_facts) do
      save(draft, filled)
    else
      {:error, {_kind, message}} -> {:error, message}
      error -> error
    end
  end

  defp item(draft) do
    photo = Photos.first_photo(draft.id)

    case photo && Photos.photo_file(photo) do
      {:ok, path, type} -> {:ok, Facts.draft(draft), {path, type}}
      _ -> {:error, "the first photo is missing"}
    end
  end

  # Only the categories the draft lacks are searched for.
  defp categorize(client, draft, facts, photo) do
    missing =
      for {market, {_, id_field, _, _}} <- @markets,
          is_nil(Map.fetch!(draft, id_field)),
          do: market

    with {:ok, found} <- search_all(client, draft, missing),
         {:ok, picks} <- pick(found, facts, photo) do
      changes =
        Enum.flat_map(picks, fn {market, {id, name}} ->
          {_, id_field, name_field, _} = @markets[market]
          [{id_field, id}, {name_field, name}]
        end)

      offered =
        Map.new(found, fn {market, list} -> {market, Enum.map(list, &Tuple.to_list/1)} end)

      choices = Map.merge(draft.listing_choices || %{}, offered)
      Drafts.update_draft(draft, [listing_choices: choices] ++ changes)
    end
  end

  defp search_all(client, draft, markets) do
    Enum.reduce_while(markets, {:ok, %{}}, fn market, {:ok, found} ->
      {marketplace, _, _, guess} = @markets[market]
      arguments = %{marketplace: marketplace, query: Map.fetch!(draft, guess)}

      case Nifty.call(client, "search_categories", arguments) do
        {:ok, %{"categories" => [_ | _] = categories}} ->
          {:cont, {:ok, Map.put(found, market, Enum.map(categories, &category/1))}}

        {:ok, _none} ->
          {:halt, {:error, "Nifty found no #{marketplace} category"}}

        error ->
          {:halt, error}
      end
    end)
  end

  defp category(%{"id" => id, "name" => name, "namePath" => path}),
    do: {id, Enum.join(path ++ [name], " > ")}

  defp pick(found, _facts, _photo) when found == %{}, do: {:ok, %{}}

  defp pick(found, facts, photo) do
    properties =
      for {market, categories} <- found do
        {market, %{type: "string", enum: Enum.map(categories, &elem(&1, 1))}}
      end

    with {:ok, answer} <- Ai.answer(@pick_rules, facts, photo, properties) do
      picks =
        Map.new(found, fn {market, categories} ->
          {market, Enum.find(categories, &(elem(&1, 1) == answer[market]))}
        end)

      if Enum.all?(picks, &elem(&1, 1)),
        do: {:ok, picks},
        else: {:error, "Claude chose a category Nifty didn't offer"}
    end
  end

  defp attributes(client, draft) do
    Enum.reduce_while(@markets, {:ok, %{}}, fn {market, {marketplace, id_field, _, _}},
                                               {:ok, found} ->
      arguments = %{marketplace: marketplace, categoryId: Map.fetch!(draft, id_field)}

      case Nifty.call(client, "get_category_attributes", arguments) do
        {:ok, %{"attributes" => list}} -> {:cont, {:ok, Map.put(found, market, list)}}
        {:ok, _other} -> {:halt, {:error, "Nifty gave no #{marketplace} attributes"}}
        error -> {:halt, error}
      end
    end)
  end

  # The account's eBay policies, which one call returns together.
  defp policies(client, ebay) do
    case Enum.find(ebay, &(&1["name"] == "Shipping policy")) do
      %{"dynamicProvider" => %{"id" => provider}} ->
        arguments = %{marketplace: "eBay", dynamicProviderId: provider, inputs: %{attributes: []}}

        case Nifty.call(client, "load_dynamic_attributes", arguments) do
          {:ok, %{"attributes" => list}} -> {:ok, list}
          {:ok, _other} -> {:error, "Nifty gave no eBay policies"}
          error -> error
        end

      _none ->
        {:error, "the eBay category has no shipping policy"}
    end
  end

  # One call, with every item photo.
  defp ask(client, draft, attributes, policies, facts) do
    plan = Attributes.plan(attributes, policies)

    with {:ok, loaded} <- load_members(client, plan.later),
         {:ok, photos} <- item_files(draft),
         plan = Attributes.add_members(plan, loaded),
         {:ok, answer} <- Ai.answer(@fill_rules, facts, photos, plan.questions) do
      Attributes.fill(plan, answer, draft.shipping_policy_id)
    end
  end

  # Each later attribute's members, in their order.
  defp load_members(client, later) do
    later
    |> Enum.reduce_while({:ok, []}, fn {_market, attribute}, {:ok, loaded} ->
      case search_members(client, attribute) do
        {:ok, members} -> {:cont, {:ok, [members | loaded]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, loaded} -> {:ok, Enum.reverse(loaded)}
      error -> error
    end
  end

  defp search_members(client, attribute) do
    arguments =
      case Attributes.scale(attribute) do
        nil -> %{attributeId: attribute["id"]}
        scale -> %{attributeId: attribute["id"], scaleId: scale}
      end

    case Nifty.call(client, "search_attribute_members", arguments) do
      {:ok, %{"attribute" => %{"members" => members}}} -> {:ok, members}
      {:ok, _other} -> {:error, "Nifty gave no #{attribute["name"]} list"}
      error -> error
    end
  end

  defp item_files(draft) do
    files = draft.id |> Photos.item_photos() |> Enum.map(&Photos.photo_file/1)

    if Enum.all?(files, &match?({:ok, _, _}, &1)),
      do: {:ok, Enum.map(files, fn {:ok, path, type} -> {path, type} end)},
      else: {:error, "an item photo is missing"}
  end

  # A category picked meanwhile has its own job, so this answer is dropped.
  defp save(asked, filled) do
    {:ok, saved?} =
      Repo.transaction(fn ->
        draft = Drafts.lock_draft(asked.id)

        if draft.state == "titled" and categories(draft) == categories(asked) do
          choices = Map.put(draft.listing_choices || %{}, "shipping", filled.shipping_choices)

          changes = [
            listing_choices: choices,
            listing_attributes: filled.attributes,
            listing_error: nil
          ]

          {:ok, _draft} = Drafts.update_draft(draft, changes ++ shipping(draft, asked, filled))

          true
        else
          false
        end
      end)

    if saved?, do: Drafts.broadcast_changed(asked.id)
    :ok
  end

  # A policy a person picked while Claude was asked stays.
  defp shipping(%{shipping_policy_id: id}, %{shipping_policy_id: id}, filled),
    do: [shipping_policy_id: filled.shipping_policy_id, shipping_policy: filled.shipping_policy]

  defp shipping(_draft, _asked, _filled), do: []

  defp categories(draft), do: {draft.ebay_category_id, draft.poshmark_category_id}

  defp choice(draft, key, id) do
    case Enum.find(draft.listing_choices[key] || [], &match?([^id, _], &1)) do
      [_, name] -> {:ok, name}
      nil -> {:error, :not_offered}
    end
  end

  defp edit(draft_id, fun) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: "titled"} = draft <- Drafts.lock_draft(draft_id),
             {:ok, changes} <- fun.(draft),
             {:ok, draft} <- Drafts.update_draft(draft, changes) do
          draft
        else
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:not_editable)
        end
      end)

    with {:ok, _draft} <- result, do: Drafts.broadcast_changed(draft_id)
    result
  end
end
