defmodule Flipper.Workers.WriteTitle do
  @moduledoc """
  Asks Claude to title a draft made from phone photos.
  """

  use Oban.Worker,
    queue: :ai,
    max_attempts: 3,
    unique: [
      period: :infinity,
      states: :incomplete,
      keys: [:draft_id]
    ]

  alias Flipper.Drafts.Titles

  @impl true
  def timeout(_job), do: :timer.minutes(5)

  @impl true
  def perform(%Oban.Job{args: %{"draft_id" => id}, attempt: attempt, max_attempts: max_attempts}) do
    case Titles.write(id) do
      :ok ->
        :ok

      {:error, reason} when attempt == max_attempts ->
        Titles.record_error(id, reason)
        {:error, reason}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
