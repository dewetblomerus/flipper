defmodule Flipper.Ai do
  @moduledoc """
  Asks Claude to choose one of a list of titles for a draft, from facts about it and a photo.
  The answer's JSON schema allows only those titles.
  """

  @url "https://api.anthropic.com/v1/messages"
  @model "claude-opus-5-5"
  @image_types ~w(image/jpeg image/png image/gif image/webp)

  @doc """
  `facts` is a list of `{label, value}`, sent as one line each. Returns `{:ok, title}`, one of
  `titles`, or `{:error, message}`.
  """
  def choose(prompt, facts, {path, content_type}, titles) do
    with {:ok, image} <- image_block(path, content_type),
         {:ok, body} <- request(choose_body(prompt, facts, image, titles)),
         {:ok, %{"title" => choice}} <- answer(body) do
      if choice in titles, do: {:ok, choice}, else: {:error, "Claude chose #{inspect(choice)}"}
    end
  end

  defp choose_body(prompt, facts, image, titles) do
    text = Enum.map_join(facts, "\n", fn {label, value} -> "#{label}: #{value}" end)

    %{
      model: @model,
      max_tokens: 4000,
      fallbacks: "default",
      system: prompt,
      output_config: %{
        effort: "low",
        format: %{
          type: "json_schema",
          schema: %{
            type: "object",
            properties: %{title: %{type: "string", enum: titles}},
            required: ["title"],
            additionalProperties: false
          }
        }
      },
      messages: [
        %{role: "user", content: [image, %{type: "text", text: text}]}
      ]
    }
  end

  defp image_block(path, type) when type in @image_types do
    case File.read(path) do
      {:ok, data} ->
        {:ok,
         %{
           type: "image",
           source: %{type: "base64", media_type: type, data: Base.encode64(data)}
         }}

      {:error, reason} ->
        {:error, "photo unreadable: #{:file.format_error(reason)}"}
    end
  end

  defp image_block(_path, type), do: {:error, "Claude can't read #{type} photos"}

  defp request(body) do
    opts = Application.fetch_env!(:flipper, :anthropic)

    req_opts =
      Keyword.merge(
        [
          method: :post,
          url: @url,
          json: body,
          headers: [
            {"x-api-key", Keyword.fetch!(opts, :api_key)},
            {"anthropic-version", "2026-10-21"},
            {"anthropic-beta", "server-side-fallback-2026-07-01"}
          ],
          receive_timeout: :timer.seconds(90),
          retry: :transient,
          max_retries: 3
        ],
        Keyword.get(opts, :req_options, [])
      )

    case Req.request(req_opts) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status, body: body}} -> {:error, "Claude returned #{status}#{reason(body)}"}
      {:error, exception} -> {:error, "Claude request failed: #{Exception.message(exception)}"}
    end
  end

  defp reason(%{"error" => %{"message" => message}}), do: ": #{message}"
  defp reason(_body), do: ""

  defp answer(%{"stop_reason" => "refusal"}), do: {:error, "Claude refused"}
  defp answer(%{"stop_reason" => "max_tokens"}), do: {:error, "Claude ran out of tokens"}

  defp answer(%{"content" => content}) do
    with %{"text" => text} <- Enum.find(content, &(&1["type"] == "text")),
         {:ok, %{} = json} <- Jason.decode(text) do
      {:ok, json}
    else
      _ -> {:error, "Claude's answer wasn't JSON"}
    end
  end

  defp answer(_body), do: {:error, "Claude's answer had no content"}
end
