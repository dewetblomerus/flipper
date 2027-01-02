defmodule Flipper.Logs do
  @moduledoc """
  The log file served at `/logs`: JSON lines, rotated by size. Prod writes it.
  """

  @file_name "flipper.log"
  # With the file being written, about 50 MB.
  @archives 4
  @file_bytes 10_000_000

  @doc """
  The `:logger` handler that writes the file in `dir`.
  """
  def handler(dir, opts \\ []) do
    config = %{
      file: String.to_charlist(Path.join(dir, @file_name)),
      max_no_bytes: Keyword.get(opts, :max_no_bytes, @file_bytes),
      max_no_files: @archives
    }

    {:handler, :log_file, :logger_std_h,
     %{config: config, formatter: {Flipper.Logs.Formatter, %{}}}}
  end

  @doc """
  The newest `:limit` lines, oldest first. `:level` keeps that level and above, and
  `:since` keeps lines from that `DateTime` on.
  """
  def read(opts) do
    limit = Keyword.fetch!(opts, :limit)
    level = opts[:level]
    since = opts[:since]

    files()
    |> Stream.flat_map(&lines/1)
    |> Stream.filter(&keep?(&1, level, since))
    |> Enum.reduce({:queue.new(), 0}, fn line, {queue, count} ->
      queue = :queue.in(line, queue)

      if count < limit,
        do: {queue, count + 1},
        else: {:queue.drop(queue), count}
    end)
    |> elem(0)
    |> :queue.to_list()
  end

  # Oldest first. The highest numbered archive is the oldest.
  defp files do
    case Application.get_env(:flipper, :log_dir) do
      nil ->
        []

      dir ->
        path = Path.join(dir, @file_name)
        Enum.map((@archives - 1)..0//-1, &"#{path}.#{&1}") ++ [path]
    end
  end

  # A file can be missing, or rotate away before it is read.
  defp lines(path) do
    case File.read(path) do
      {:ok, data} -> String.split(data, "\n", trim: true)
      {:error, _reason} -> []
    end
  end

  defp keep?(line, level, since) do
    case Jason.decode(line) do
      {:ok, %{"level" => line_level, "time" => time}} ->
        at_level?(line_level, level) and since?(time, since)

      _partial ->
        false
    end
  end

  defp at_level?(_line_level, nil), do: true

  defp at_level?(line_level, level),
    do: Logger.compare_levels(String.to_existing_atom(line_level), level) != :lt

  defp since?(_time, nil), do: true

  defp since?(time, since) do
    {:ok, time, 0} = DateTime.from_iso8601(time)
    DateTime.compare(time, since) != :lt
  end
end
