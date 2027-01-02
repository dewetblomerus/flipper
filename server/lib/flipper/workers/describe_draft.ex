defmodule Flipper.Workers.DescribeDraft do
  @moduledoc """
  Asks Claude to describe a draft: its canned description and categories.
  """

  use Oban.Worker,
    queue: :ai,
    max_attempts: 3,
    unique: [
      period: :infinity,
      states: :incomplete,
      keys: [:draft_id]
    ]

  alias Flipper.Descriptions

  @impl true
  def timeout(_job), do: :timer.minutes(2)

  @impl true
  def perform(%Oban.Job{args: %{"draft_id" => id}, attempt: attempt, max_attempts: max_attempts}) do
    case Descriptions.describe(id) do
      :ok ->
        :ok

      {:error, reason} when attempt == max_attempts ->
        Descriptions.record_error(id, reason)
        {:error, reason}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
