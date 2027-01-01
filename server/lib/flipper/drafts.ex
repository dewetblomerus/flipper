defmodule Flipper.Drafts do
  @moduledoc """
  Lists drafts and moves them through their states.
  """

  import Ecto.Query

  alias Flipper.Descriptions
  alias Flipper.Drafts.Draft
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Repo

  @doc """
  Subscribes to every draft's messages.
  """
  def subscribe, do: Phoenix.PubSub.subscribe(Flipper.PubSub, "drafts")

  @doc """
  Lists unfinished drafts: furthest along first, then the oldest eBay listing.
  """
  def list_drafts do
    photos = from p in Photo, order_by: p.position

    Repo.all(
      from d in Draft,
        where: d.state != "finished",
        order_by: [
          desc: fragment("array_position(?::text[], ?::text)", ^Draft.states(), d.state),
          asc_nulls_last: d.listed_at,
          asc: d.id
        ],
        preload: [photos: ^photos]
    )
  end

  def get_draft!(id) do
    photos = from p in Photo, order_by: p.position

    Draft
    |> Repo.get!(id)
    |> Repo.preload([:canned_description, photos: photos])
  end

  def transition(%Draft{state: "grouped"} = draft, :titled) do
    update_state(draft, "titled")
  end

  def transition(%Draft{state: "titled"} = draft, :sending) do
    update_state(draft, "sending")
  end

  def transition(%Draft{state: "sending"} = draft, :titled) do
    update_state(draft, "titled")
  end

  def transition(%Draft{state: "sending"} = draft, :finished) do
    update_state(draft, "finished")
  end

  def transition(%Draft{state: "photos_taken"} = draft, :photo_edits_drafted) do
    update_state(draft, "photo_edits_drafted")
  end

  def transition(%Draft{state: "photo_edits_drafted"} = draft, :photos_taken) do
    update_state(draft, "photos_taken")
  end

  def transition(%Draft{state: "photo_edits_drafted"} = draft, :photo_edits_approved) do
    update_state(draft, "photo_edits_approved")
  end

  def transition(%Draft{}, _to), do: {:error, :invalid_transition}

  @doc """
  Moves the draft to review once the first photo has an edit and its description is chosen
  and personalized.
  """
  def advance(draft_id) do
    draft_id
    |> lock_and_advance()
    |> case do
      {:ok, :ok} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Approves the chosen description. The photo pick calls it inside its transaction.
  """
  def approve(draft_id) do
    with {:ok, draft} <- described(lock_draft(draft_id)) do
      transition(draft, :photo_edits_approved)
    end
  end

  @doc """
  Tells every page showing the draft that it changed.
  """
  def broadcast_changed(draft_id) do
    message = {:draft_changed, draft_id}
    Phoenix.PubSub.broadcast(Flipper.PubSub, "draft:#{draft_id}", message)
    Phoenix.PubSub.broadcast(Flipper.PubSub, "drafts", message)
  end

  @doc false
  def lock_draft(id) do
    Repo.one!(from d in Draft, where: d.id == ^id, lock: "FOR UPDATE")
  end

  @doc false
  def update_draft(draft, changes) do
    draft
    |> Ecto.Changeset.change(changes)
    |> Repo.update()
  end

  @doc false
  # Inside a transaction: a failed insert rolls it back.
  def insert_job(changeset) do
    case Oban.insert(changeset) do
      {:ok, _job} -> :ok
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp update_state(draft, state), do: update_draft(draft, state: state)

  defp lock_and_advance(draft_id) do
    Repo.transaction(fn ->
      draft = lock_draft(draft_id)

      if edits_pending?(draft_id) or not described?(draft) do
        :ok
      else
        finish_transition(draft)
      end
    end)
  end

  defp described?(%Draft{canned_description_id: id, personalization: text}),
    do: not is_nil(id) and is_binary(text)

  defp edits_pending?(draft_id) do
    case Photos.first_photo(draft_id) do
      %Photo{edited_path: nil} -> true
      _photo -> false
    end
  end

  defp finish_transition(draft) do
    case transition(draft, :photo_edits_drafted) do
      {:ok, _draft} -> :ok
      {:error, :invalid_transition} -> :ok
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp described(%Draft{canned_description_id: nil}), do: {:error, :no_description}
  defp described(%Draft{personalization: nil}), do: {:error, :personalizing}

  defp described(draft) do
    draft = Repo.preload(draft, :canned_description)
    update_draft(draft, description: Descriptions.compose(draft))
  end
end
