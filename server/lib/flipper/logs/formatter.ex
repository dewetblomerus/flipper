defmodule Flipper.Logs.Formatter do
  @moduledoc """
  Formats a log event as one line of JSON, without secrets.
  """

  alias Flipper.Logs.Redact

  @metadata [:request_id, :worker, :job_id, :args, :attempt, :max_attempts, :error, :stacktrace]
  # Keeps one event from filling the log.
  @max_chars 50_000

  def format(%{level: level, meta: meta} = event, _config) do
    line(level, meta, message(event))
  rescue
    # :logger would print the raw event, secrets and all.
    _error -> line(level, meta, "a log event couldn't be formatted")
  end

  defp line(level, meta, message) do
    fields =
      for key <- @metadata, value = meta[key], value != nil do
        {key, value(value)}
      end

    time = DateTime.from_unix!(meta.time, :microsecond)

    json =
      Jason.OrderedObject.new(
        [time: DateTime.to_iso8601(time), level: level, message: clean(message)] ++ fields
      )

    [Jason.encode_to_iodata!(json), ?\n]
  end

  # Elixir's own text for a message or a report.
  defp message(event) do
    {_module, config} = Logger.Formatter.new(format: "$message", colors: [enabled: false])

    event |> Logger.Formatter.format(config) |> IO.chardata_to_string()
  end

  defp value(value) when is_number(value), do: value
  defp value(value) when is_binary(value), do: clean(value)
  defp value(value), do: value |> inspect() |> clean()

  # Redacts first, so a cut can't leave part of a secret.
  defp clean(text) do
    text |> String.replace_invalid() |> Redact.redact() |> String.slice(0, @max_chars)
  end
end
