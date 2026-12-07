defmodule Flipper.WorkerTimeoutsTest do
  use ExUnit.Case, async: true

  test "every worker times out before its job is rescued" do
    config = Application.fetch_env!(:flipper, Oban)
    rescue_after = Oban.Period.to_milliseconds(config[:lifeline][:rescue_after])

    {:ok, modules} = :application.get_key(:flipper, :modules)
    workers = Enum.filter(modules, &worker?/1)
    assert workers != []

    for worker <- workers do
      assert worker.timeout(%Oban.Job{}) < rescue_after, inspect(worker)
    end
  end

  defp worker?(module) do
    Oban.Worker in Enum.flat_map(
      Keyword.get_values(module.module_info(:attributes), :behaviour),
      & &1
    )
  end
end
