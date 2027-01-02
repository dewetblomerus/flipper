defmodule Flipper.Workers.DeleteSentPhotos do
  @moduledoc """
  Deletes the photos of drafts sent to Nifty long enough ago. It runs daily.
  """

  # The next day's run is the retry.
  use Oban.Worker, queue: :upkeep, max_attempts: 1

  alias Flipper.Drafts

  @impl true
  def timeout(_job), do: :timer.minutes(5)

  @impl true
  def perform(_job), do: Drafts.delete_sent_photos()
end
