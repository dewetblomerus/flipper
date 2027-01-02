defmodule Flipper.Drafts.Sending do
  @moduledoc """
  A person's review of a draft: their edits, and sending it to Nifty.
  """

  import Ecto.Changeset, except: [change: 2]
  import Ecto.Query

  alias Flipper.Drafts
  alias Flipper.Drafts.Condition
  alias Flipper.Drafts.Draft
  alias Flipper.Photos
  alias Flipper.Repo
  alias Flipper.Workers.SendToNifty

  @fields [:title, :description, :sku, :price, :condition]
  @labels %{
    title: "title",
    description: "description",
    sku: "SKU",
    price: "price",
    condition: "condition",
    ebay_category: "eBay category",
    poshmark_category: "Poshmark category",
    shipping_policy: "shipping policy"
  }
  # Picked from Nifty's lists, not typed.
  @listing_fields [:ebay_category, :poshmark_category, :shipping_policy]
  @max_photos 24
  @lost "Sending stopped before it finished"

  @doc """
  A person's edit, which leaves every field filled, within Nifty's limits.
  """
  def change(%Draft{} = draft, attrs \\ %{}) do
    draft
    |> cast(attrs, @fields)
    |> validate_required(@fields)
    |> validate_length(:title, max: 80)
    |> validate_length(:description, max: 1500)
    |> validate_length(:sku, max: 50)
    |> validate_number(:price, greater_than: 0, less_than: 1_000_000)
    |> validate_inclusion(:condition, Condition.values())
  end

  @doc """
  The fields a person has yet to fill in, in form order.
  """
  def blank_fields(%Draft{} = draft),
    do: Enum.filter(@fields, &(Map.fetch!(draft, &1) in [nil, ""]))

  @doc """
  Saves a person's edit, until the draft is sent.
  """
  def update(draft_id, attrs) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: "titled"} = draft <- Drafts.lock_draft(draft_id),
             false <- writing?(draft),
             {:ok, draft} <- Repo.update(change(draft, attrs)) do
          draft
        else
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:not_editable)
        end
      end)

    with {:ok, _draft} <- result, do: Drafts.broadcast_changed(draft_id)
    result
  end

  @doc """
  Whether Claude is still writing the description, which would replace a person's.
  """
  def writing?(%Draft{} = draft) do
    is_nil(draft.description) and is_nil(draft.description_error) and
      is_nil(draft.personalization_error)
  end

  @doc """
  The names of what the draft still needs before it can be sent.
  """
  def missing(%Draft{} = draft) do
    fields = @fields ++ @listing_fields
    missing = for field <- fields, Map.fetch!(draft, field) in [nil, ""], do: @labels[field]

    # A changed category leaves its attributes to fill again.
    if is_nil(draft.listing_attributes) and missing == [],
      do: ["listing details"],
      else: missing
  end

  @doc """
  Whether a create got no answer, so Nifty may or may not have the item.
  """
  def unanswered?(%Draft{nifty_item_id: id, nifty_create_started_at: at}),
    do: is_nil(id) and not is_nil(at)

  @doc """
  Queues the draft for Nifty.
  """
  def send_to_nifty(draft_id), do: queue(draft_id, [])

  @doc """
  Queues a draft again once a person has seen that Nifty doesn't have it.
  """
  def send_again(draft_id), do: queue(draft_id, nifty_create_started_at: nil)

  @doc """
  Returns a draft that couldn't be sent to review, with why.
  """
  def fail(draft_id, reason) when is_binary(reason) do
    {:ok, _result} =
      Repo.transaction(fn ->
        with %Draft{state: "sending"} = draft <- Drafts.lock_draft(draft_id) do
          {:ok, draft} = Drafts.transition(draft, :titled)
          {:ok, _draft} = Drafts.update_draft(draft, nifty_error: reason)
        end
      end)

    Drafts.broadcast_changed(draft_id)
  end

  @doc """
  Fails each draft being sent with no job left to send it.
  """
  def record_lost do
    queued =
      from j in Oban.Job,
        where: j.worker == ^inspect(SendToNifty),
        where: j.state in ["suspended", "scheduled", "available", "executing", "retryable"],
        where: fragment("(?->>'draft_id')::bigint", j.args) == parent_as(:draft).id

    from(d in Draft,
      as: :draft,
      where: d.state == "sending" and not exists(queued),
      select: d.id
    )
    |> Repo.all()
    |> Enum.each(&fail(&1, @lost))
  end

  defp queue(draft_id, changes) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: "titled"} = draft <- Drafts.lock_draft(draft_id),
             :ok <- ready(draft),
             {:ok, draft} <- Drafts.transition(draft, :sending),
             {:ok, draft} <- Drafts.update_draft(draft, [nifty_error: nil] ++ changes),
             {:ok, %Oban.Job{conflict?: false}} <-
               Oban.insert(SendToNifty.new(%{draft_id: draft_id})) do
          draft
        else
          {:ok, %Oban.Job{conflict?: true}} -> Repo.rollback(:job_already_queued)
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:invalid_transition)
        end
      end)

    with {:ok, _draft} <- result, do: Drafts.broadcast_changed(draft_id)
    result
  end

  defp ready(draft) do
    photos = length(Photos.item_photos(draft.id))

    cond do
      missing(draft) != [] -> {:error, :incomplete}
      photos not in 1..@max_photos -> {:error, :photo_count}
      true -> :ok
    end
  end
end
