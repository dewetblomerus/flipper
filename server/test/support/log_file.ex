defmodule Flipper.LogFile do
  @moduledoc """
  Writes a test's log events to a real log file.
  """

  import ExUnit.Callbacks, only: [on_exit: 1]

  @doc """
  Adds prod's file handler, on a fresh directory, and returns the directory.
  """
  def start(opts \\ []) do
    dir = Path.expand("../../tmp/test_logs/#{System.unique_integer([:positive])}", __DIR__)
    {:handler, id, module, config} = Flipper.Logs.handler(dir, opts)
    before = Application.fetch_env(:flipper, :log_dir)
    Application.put_env(:flipper, :log_dir, dir)
    :ok = :logger.add_handler(id, module, config)

    on_exit(fn ->
      :logger.remove_handler(id)
      File.rm_rf!(dir)

      case before do
        {:ok, value} -> Application.put_env(:flipper, :log_dir, value)
        :error -> Application.delete_env(:flipper, :log_dir)
      end
    end)

    dir
  end

  def flush, do: :ok = :logger_std_h.filesync(:log_file)
end
