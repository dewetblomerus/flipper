defmodule Flipper.Workers.PersonalizeDescription do
  @moduledoc """
  Asks Claude to personalize a draft's chosen canned description.
  """

  use Oban.Worker,
    queue: :ai,
    max_attempts: 3,
    unique: [
      period: :infinity,
      states: :incomplete,
      keys: [:draft_id, :canned_description_id]
    ]

  alias Flipper.Descriptions

  @impl true
  def timeout(_job), do: :timer.minutes(2)

  @impl true
  def perform(%Oban.Job{
        args: %{"draft_id" => id, "canned_description_id" => canned_id},
        attempt: attempt,
        max_attempts: max_attempts
      }) do
    case Descriptions.personalize(id, canned_id) do
      :ok ->
        :ok

      {:error, reason} when attempt == max_attempts ->
        Descriptions.record_personalization_error(id, canned_id, reason)
        {:error, reason}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
