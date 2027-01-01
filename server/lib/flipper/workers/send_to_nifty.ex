defmodule Flipper.Workers.SendToNifty do
  @moduledoc """
  Sends a reviewed draft to Nifty. A failure returns it to review, where a person sends it
  again.
  """

  use Oban.Worker,
    queue: :nifty,
    max_attempts: 1,
    unique: [period: :infinity, states: :incomplete, keys: [:draft_id]]

  alias Flipper.Drafts.Sending
  alias Flipper.Nifty.Listing

  @impl true
  def timeout(_job), do: :timer.minutes(5)

  @impl true
  def perform(%Oban.Job{args: %{"draft_id" => id}}) do
    with {:error, reason} <- Listing.send_draft(id) do
      message = message(reason)
      Sending.fail(id, message)
      {:cancel, message}
    end
  end

  defp message({_kind, message}), do: message
  defp message(message), do: message
end
