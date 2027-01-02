defmodule Flipper.Workers.FillListing do
  @moduledoc """
  Picks a draft's categories, shipping policy, and required attributes. It runs with the
  sends, so calls to Nifty stay serial, and a person retries a failure.
  """

  # An executing job may hold an older category, so another can queue behind it.
  use Oban.Worker,
    queue: :nifty,
    max_attempts: 1,
    unique: [
      period: :infinity,
      states: [:suspended, :scheduled, :available, :retryable],
      keys: [:draft_id]
    ]

  alias Flipper.Listings

  @impl true
  def timeout(_job), do: :timer.minutes(5)

  @impl true
  def perform(%Oban.Job{args: %{"draft_id" => id}}) do
    with {:error, reason} <- Listings.fill(id) do
      Listings.record_error(id, reason)
      {:cancel, reason}
    end
  end
end
