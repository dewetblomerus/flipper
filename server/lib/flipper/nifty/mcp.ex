defmodule Flipper.Nifty.Mcp do
  @moduledoc """
  A minimal MCP client for Nifty over streamable HTTP. It never retries, so one call can't
  create two items.
  """

  @url "https://api.nifty.ai/api/mcp"
  @version "2025-06-18"

  @doc "Opens an MCP session with an access token."
  def connect(access_token) do
    client = %{token: access_token, session_id: nil}

    params = %{
      protocolVersion: @version,
      capabilities: %{},
      clientInfo: %{name: "Flipper", version: "0.1.0"}
    }

    with {:ok, response} <- post(client, message("initialize", params, 1)),
         {:ok, _result} <- result(response, 1) do
      client = %{
        client
        | session_id: response |> Req.Response.get_header("mcp-session-id") |> List.first()
      }

      with {:ok, _} <- post(client, %{jsonrpc: "2.0", method: "notifications/initialized"}) do
        {:ok, client}
      end
    end
  end

  @doc "Lists every tool with its input schema."
  def list_tools(client, cursor \\ nil, tools \\ []) do
    params = if cursor, do: %{cursor: cursor}, else: %{}

    with {:ok, result} <- request(client, "tools/list", params) do
      tools = tools ++ result["tools"]

      case result["nextCursor"] do
        nil -> {:ok, tools}
        next -> list_tools(client, next, tools)
      end
    end
  end

  def call_tool(client, name, arguments) do
    case request(client, "tools/call", %{name: name, arguments: arguments}) do
      {:ok, %{"isError" => true} = result} ->
        {:error, {:rejected, "#{name} failed: #{text(result)}"}}

      other ->
        other
    end
  end

  defp text(%{"content" => content}), do: Enum.map_join(content, " ", &(&1["text"] || ""))
  defp text(result), do: inspect(result)

  defp request(client, method, params) do
    id = System.unique_integer([:positive])

    with {:ok, response} <- post(client, message(method, params, id)) do
      result(response, id)
    end
  end

  defp message(method, params, id), do: %{jsonrpc: "2.0", id: id, method: method, params: params}

  defp post(client, body) do
    headers =
      [{"accept", "application/json, text/event-stream"}, {"mcp-protocol-version", @version}] ++
        if(client.session_id, do: [{"mcp-session-id", client.session_id}], else: [])

    opts =
      [
        url: @url,
        json: body,
        headers: headers,
        auth: {:bearer, client.token},
        retry: false,
        redirect: false,
        receive_timeout: :timer.seconds(60)
      ]
      |> Keyword.merge(Application.get_env(:flipper, :nifty_req_options, []))

    case Req.post(opts) do
      {:ok, %{status: status} = response} when status in 200..299 ->
        {:ok, response}

      {:ok, %{status: 401}} ->
        {:error, {:refused, "Nifty returned 401"}}

      {:ok, %{status: status, body: body}} ->
        {:error, "Nifty returned #{status}: #{inspect(body)}"}

      {:error, exception} ->
        {:error, "Nifty request failed: #{Exception.message(exception)}"}
    end
  end

  # The answer is one JSON message, or an event stream that holds it.
  defp result(%{body: body}, id) do
    case body |> messages() |> Enum.find(&(&1["id"] == id)) do
      %{"result" => result} ->
        {:ok, result}

      %{"error" => error} ->
        {:error, {:rejected, "Nifty error #{error["code"]}: #{error["message"]}"}}

      _ ->
        {:error, "Nifty sent no answer"}
    end
  end

  defp messages(%{} = body), do: [body]

  defp messages(body) when is_binary(body) do
    for event <- String.split(body, ~r/\r?\n\r?\n/),
        data = data(event),
        {:ok, %{} = message} <- [Jason.decode(data)],
        do: message
  end

  defp messages(_body), do: []

  defp data(event) do
    for("data:" <> line <- String.split(event, ~r/\r?\n/), do: String.trim_leading(line))
    |> Enum.join("\n")
  end
end
