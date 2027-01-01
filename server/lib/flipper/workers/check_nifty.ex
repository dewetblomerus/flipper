defmodule Flipper.Workers.CheckNifty do
  @moduledoc """
  Finds a dead Nifty sign-in before a draft needs it. It runs daily.
  """

  use Oban.Worker,
    queue: :upkeep,
    max_attempts: 3,
    unique: [period: :infinity, states: :incomplete]

  alias Flipper.Nifty

  @impl true
  def timeout(_job), do: :timer.minutes(5)

  @impl true
  def perform(_job), do: Nifty.check()
end
