defmodule Flipper.Logs.JobsTest do
  # Adds a logger handler, and sets application env.
  use Flipper.DataCase, async: false

  alias Flipper.LogFile
  alias Flipper.Nifty.Store
  alias Flipper.NiftyStub
  alias Flipper.Workers.CheckNifty

  defmodule Crash do
    use Oban.Worker, queue: :upkeep, max_attempts: 1

    # Fails with the secret among the arguments in the stacktrace.
    @impl true
    def perform(_job), do: only_atoms(Application.fetch_env!(:flipper, :anthropic)[:api_key])

    defp only_atoms(value) when is_atom(value), do: value
  end

  defmodule Cancel do
    use Oban.Worker, queue: :upkeep, max_attempts: 1

    @impl true
    def perform(_job), do: {:cancel, "Nifty said no"}
  end

  setup do
    dir = LogFile.start()
    on_exit(fn -> File.rm_rf!(Store.dir()) end)
    %{log: Path.join(dir, "flipper.log")}
  end

  defp run(job) do
    Oban.insert!(job)
    Oban.drain_queue(queue: :upkeep)
    LogFile.flush()
  end

  defp logged(file) do
    file |> File.read!() |> String.split("\n", trim: true) |> Enum.map(&Jason.decode!/1)
  end

  test "a secret in a failed call stays out of the log", %{log: file} do
    NiftyStub.sign_in()

    Req.Test.stub(Flipper.Nifty, fn conn ->
      conn
      |> Plug.Conn.put_status(500)
      |> Req.Test.json(%{
        echo: "Bearer token-abc123",
        access_token: "opaque-access",
        refresh_token: "opaque-refresh"
      })
    end)

    run(CheckNifty.new(%{}))

    assert [%{"level" => "error", "worker" => "Flipper.Workers.CheckNifty"} = line] =
             logged(file)

    assert line["error"] =~ "Nifty returned 500"
    assert %{"attempt" => 1, "max_attempts" => 3, "args" => "{}"} = line

    for secret <- ~w(token-abc123 opaque-access opaque-refresh) do
      refute File.read!(file) =~ secret
    end
  end

  test "a crash is logged with its stacktrace, without the arguments", %{log: file} do
    run(Crash.new(%{}))

    assert [%{"level" => "error", "error" => error, "stacktrace" => stacktrace}] = logged(file)
    assert error =~ "FunctionClauseError"
    assert stacktrace =~ "only_atoms/1"
    refute File.read!(file) =~ "test-key"
  end

  test "a cancelled job is logged", %{log: file} do
    run(Cancel.new(%{}))

    assert [%{"error" => "cancelled: Nifty said no"}] = logged(file)
  end
end
