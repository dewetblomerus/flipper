defmodule Flipper.Workers.RecordLostClassifications do
  @moduledoc """
  Records an error on each unread photo, untitled draft, and unsent draft with no job left
  to finish it, so a person can retry it.
  """

  # The next minute's run is the retry.
  use Oban.Worker, queue: :upkeep, max_attempts: 1

  alias Flipper.Drafts.Sending
  alias Flipper.Drafts.Titles
  alias Flipper.Listings
  alias Flipper.Photos

  @impl true
  def timeout(_job), do: :timer.minutes(5)

  @impl true
  def perform(_job) do
    Photos.record_lost_classifications()
    Titles.record_lost()
    Listings.record_lost()
    Sending.record_lost()
  end
end
