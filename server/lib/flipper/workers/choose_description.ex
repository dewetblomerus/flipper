defmodule Flipper.Workers.ChooseDescription do
  @moduledoc """
  Asks Claude to choose a draft's canned description.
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
    case Descriptions.choose(id) do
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
