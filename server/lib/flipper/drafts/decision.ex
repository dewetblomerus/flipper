defmodule Flipper.Drafts.Decision do
  @moduledoc """
  A choice a person owes a draft.
  """

  import Ecto.Query

  alias Flipper.Drafts.Draft
  alias Flipper.Repo

  defstruct [:draft_id, :kind]

  # Listed in this order.
  @kinds [send: "titled", photo_pick: "photo_edits_drafted"]

  @doc """
  Lists pending decisions: drafts to send, then photo picks, oldest draft first in each.
  """
  def pending do
    for {kind, state} <- @kinds, id <- draft_ids(kind, state) do
      %__MODULE__{draft_id: id, kind: kind}
    end
  end

  @doc """
  Whether the draft is still where the decision was offered, ready or not.
  """
  def open?(%__MODULE__{draft_id: id, kind: kind}) do
    Repo.exists?(from d in Draft, where: d.id == ^id and d.state == ^@kinds[kind])
  end

  # A draft is offered once Claude has finished with its description, or failed.
  defp draft_ids(:send, state) do
    Repo.all(
      from d in in_state(state),
        where:
          not is_nil(d.folder) and
            (not is_nil(d.description) or not is_nil(d.description_error) or
               not is_nil(d.personalization_error))
    )
  end

  defp draft_ids(_kind, state), do: Repo.all(in_state(state))

  defp in_state(state),
    do: from(d in Draft, where: d.state == ^state, order_by: d.id, select: d.id)
end
