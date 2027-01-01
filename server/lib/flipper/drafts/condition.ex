defmodule Flipper.Drafts.Condition do
  @moduledoc """
  The conditions Nifty accepts, and what a note's words for one mean.
  """

  @options [
    {"New with tags", "NEW"},
    {"New without tags", "LIKE_NEW"},
    {"New with imperfections", "NEW_WITH_IMPERFECTIONS"},
    {"Used, excellent", "EXCELLENT"},
    {"Used, good", "GOOD"},
    {"Used, fair", "FAIR"}
  ]

  # The migration that added `drafts.condition` reads notes the same way.
  @words %{
    "new" => "NEW",
    "new with tags" => "NEW",
    "nwt" => "NEW",
    "like new" => "LIKE_NEW",
    "new without tags" => "LIKE_NEW",
    "nwot" => "LIKE_NEW",
    "new with imperfections" => "NEW_WITH_IMPERFECTIONS",
    "excellent" => "EXCELLENT",
    "good" => "GOOD",
    "fair" => "FAIR"
  }

  def options, do: @options

  def values, do: Enum.map(@options, &elem(&1, 1))

  def label(value), do: Enum.find_value(@options, fn {label, v} -> v == value && label end)

  @doc """
  The condition a note's words name, or nil when a person has to pick.
  """
  def from_note(nil), do: nil
  def from_note(words), do: @words[words |> String.trim() |> String.downcase()]
end
