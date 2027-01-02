defmodule Flipper.Logs.Jobs do
  @moduledoc """
  Logs each failed Oban job: one that errored, crashed, timed out, or cancelled itself.
  """

  require Logger

  alias Flipper.Logs.Redact

  def attach do
    events = [[:oban, :job, :exception], [:oban, :job, :stop]]
    :telemetry.attach_many(__MODULE__, events, &__MODULE__.handle/4, nil)
  end

  def handle([:oban, :job, :exception], _measurements, metadata, _config) do
    %{job: job, kind: kind, reason: reason, stacktrace: stacktrace} = metadata
    log(job, Exception.format_banner(kind, reason, stacktrace), format(stacktrace))
  end

  def handle([:oban, :job, :stop], _measurements, %{state: :cancelled} = metadata, _config) do
    {:cancel, reason} = metadata.result
    log(metadata.job, "cancelled: #{text(reason)}", "")
  end

  def handle(_event, _measurements, _metadata, _config), do: :ok

  defp log(job, error, stacktrace) do
    error = Redact.redact(error)
    stacktrace = Redact.redact(stacktrace)
    args = job.args |> Jason.encode!() |> Redact.redact()

    # These keys are for the log file. Stdout prints the message alone.
    # credo:disable-for-next-line Credo.Check.Warning.MissedMetadataKeyInLoggerConfig
    Logger.error(
      "#{job.worker} failed, attempt #{job.attempt}/#{job.max_attempts}, args #{args}\n" <>
        "#{error}\n#{stacktrace}",
      worker: job.worker,
      job_id: job.id,
      args: args,
      attempt: job.attempt,
      max_attempts: job.max_attempts,
      error: error,
      stacktrace: stacktrace
    )
  end

  # A frame can hold the call's arguments, secrets and all, so only their count stays.
  defp format(stacktrace) do
    stacktrace
    |> Enum.map(fn
      {module, function, args, location} when is_list(args) ->
        {module, function, length(args), location}

      {function, args, location} when is_list(args) ->
        {function, length(args), location}

      frame ->
        frame
    end)
    |> Exception.format_stacktrace()
  end

  defp text(reason) when is_binary(reason), do: reason
  defp text(reason), do: inspect(reason)
end
