defmodule Flipper.Workers.ClassifyPhoto do
  @moduledoc """
  Asks Claude whether an uploaded photo is a sticky note, and what it says.
  """

  # Behind the description jobs a person waits on.
  use Oban.Worker,
    queue: :ai,
    priority: 1,
    max_attempts: 3,
    unique: [
      period: :infinity,
      states: :incomplete,
      keys: [:photo_id]
    ]

  alias Flipper.Photos

  @impl true
  def timeout(_job), do: :timer.minutes(2)

  @impl true
  def perform(%Oban.Job{args: %{"photo_id" => id}, attempt: attempt, max_attempts: max_attempts}) do
    case Photos.classify(id) do
      :ok ->
        :ok

      {:error, reason} when attempt == max_attempts ->
        Photos.record_classification_error(id, reason)
        {:error, reason}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
