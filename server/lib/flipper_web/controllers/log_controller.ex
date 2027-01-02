defmodule FlipperWeb.LogController do
  @moduledoc """
  Serves recent logs as JSON lines, for coding agents on the home network.
  """

  use FlipperWeb, :controller

  alias Flipper.Logs

  @levels ~w(debug info notice warning error critical alert emergency)
  @units %{"m" => :minute, "h" => :hour, "d" => :day}

  def index(conn, params) do
    with {:ok, level} <- level(params["level"]),
         {:ok, since} <- since(params["since"]),
         {:ok, limit} <- limit(params["limit"]) do
      body = Enum.map(Logs.read(level: level, since: since, limit: limit), &[&1, ?\n])

      conn
      |> put_resp_content_type("application/x-ndjson")
      |> send_resp(200, body)
    else
      {:error, message} -> send_resp(conn, 400, message <> "\n")
    end
  end

  defp level(nil), do: {:ok, nil}
  defp level(level) when level in @levels, do: {:ok, String.to_existing_atom(level)}
  defp level(_level), do: {:error, "level is one of #{Enum.join(@levels, ", ")}"}

  defp since(nil), do: {:ok, nil}

  defp since(since) do
    with true <- is_binary(since),
         [_, count, unit] <- Regex.run(~r/\A(\d{1,6})([mhd])\z/, since) do
      {:ok, DateTime.add(DateTime.utc_now(), -String.to_integer(count), @units[unit])}
    else
      _ -> {:error, "since is like 30m, 1h, or 2d"}
    end
  end

  defp limit(nil), do: {:ok, 500}

  defp limit(limit) do
    with true <- is_binary(limit),
         {limit, ""} when limit > 0 <- Integer.parse(limit) do
      {:ok, limit}
    else
      _ -> {:error, "limit is a positive number"}
    end
  end
end
