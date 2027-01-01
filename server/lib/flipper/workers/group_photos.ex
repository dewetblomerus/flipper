defmodule Flipper.Workers.GroupPhotos do
  @moduledoc """
  Groups classified inbox photos into drafts. It runs after each classification, and each
  minute.
  """

  # The next minute's run is the retry.
  use Oban.Worker, queue: :upkeep, max_attempts: 1

  alias Flipper.Drafts.Grouping

  @impl true
  def timeout(_job), do: :timer.minutes(5)

  @impl true
  def perform(_job), do: Grouping.group()
end
