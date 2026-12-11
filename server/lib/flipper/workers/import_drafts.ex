defmodule Flipper.Workers.ImportDrafts do
  @moduledoc """
  Imports the Seller Hub drafts list: hourly, as a server starts, and when a person asks.
  One import job waits or runs at a time.
  """

  alias Flipper.Ebay.Priority

  use Oban.Worker,
    queue: :ebay_cookie_requests,
    priority: Priority.unattended_read(),
    max_attempts: 1,
    unique: [period: :infinity, states: :incomplete, fields: [:worker]]

  alias Flipper.Ebay.Session
  alias Flipper.Ebay.Sync

  require Logger

  @impl true
  def timeout(_job), do: :timer.minutes(5)

  @impl true
  def perform(_job) do
    result =
      case Session.status() do
        :ok -> import_drafts()
        _status -> {:cancel, "eBay cookie needs attention"}
      end

    Sync.broadcast_import(result)
    result
  end

  defp import_drafts do
    with {:error, reason} <- Sync.import_from_ebay() do
      Logger.warning("eBay drafts import failed: #{reason}")
      {:error, reason}
    end
  end
end
