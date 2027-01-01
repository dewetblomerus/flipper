defmodule Flipper.Descriptions.Facts do
  @moduledoc """
  What Claude is told about a draft, as `{label, value}`, leaving out what's missing: its
  title and its note.
  """

  import Ecto.Query

  alias Flipper.Drafts.Draft
  alias Flipper.Photos.Photo
  alias Flipper.Repo

  @note_label "The human listing expert wrote this note"
  @note_rule "The human listing expert held the item and wrote the note about it. Trust the " <>
               "note over what the photos suggest, and follow any category or other direction " <>
               "it gives. Never put the SKU, price, or bin numbers in what you write."

  @doc """
  The facts for choosing a canned description and personalizing it.
  """
  def draft(%Draft{} = draft), do: present([{"Title", draft.title}]) ++ note(draft.id)

  @doc """
  What the draft's note says of the item. Its SKU and price are left out.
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

  defp present(facts), do: Enum.reject(facts, fn {_label, value} -> value in [nil, ""] end)
end
