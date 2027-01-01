defmodule Flipper.Workers.AlertNiftyReconnect do
  @moduledoc """
  Sends the Pushover alert for a refused Nifty sign-in. A failed send is retried.
  """

  use Oban.Worker, queue: :upkeep, max_attempts: 10
  use FlipperWeb, :verified_routes

  alias Flipper.Nifty
  alias Flipper.Pushover

  @impl true
  def timeout(_job), do: :timer.minutes(2)

  @impl true
  def perform(_job) do
    case Nifty.status() do
      {:refused, reason} ->
        Pushover.notify(
          "Flipper needs Nifty reconnected",
          "#{reason}\n#{url(~p"/nifty")}",
          Application.fetch_env!(:flipper, :pushover)
        )

      _reconnected ->
        :ok
    end
  end
end
