defmodule Flipper.Ai do
  @moduledoc """
  Asks Claude about a draft, from facts about it and a photo. Each answer follows a JSON
  schema.
  """

  @url "https://api.anthropic.com/v1/messages"
  @model "claude-opus-5-5"
  @image_types ~w(image/jpeg image/png image/gif image/webp)

  @doc """
  Chooses one of `titles`. `facts` is a list of `{label, value}`, sent as one line each.
  Returns `{:ok, title}` or `{:error, message}`.
  """
  def choose(prompt, facts, photo, titles) do
    schema = object(title: %{type: "string", enum: titles})

    with {:ok, %{"title" => choice}} <- ask(prompt, facts, photo, schema, "low") do
      if choice in titles, do: {:ok, choice}, else: {:error, "Claude chose #{inspect(choice)}"}
    end
  end

  @doc """
  Writes the sentences that personalize a description. Returns `{:ok, text}` or
  `{:error, message}`.
  """
  def personalize(prompt, facts, photo) do
    schema = object(personalization: %{type: "string"})

    case ask(prompt, facts, photo, schema, "medium") do
      {:ok, %{"personalization" => text}} when is_binary(text) and text != "" ->
        {:ok, String.trim(text)}

      {:ok, _answer} ->
        {:error, "Claude wrote no personalization"}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp object(properties) do
    %{
      type: "object",
      properties: Map.new(properties),
      required: Enum.map(properties, fn {name, _type} -> to_string(name) end),
      additionalProperties: false
    }
  end

  defp ask(prompt, facts, {path, content_type}, schema, effort) do
    with {:ok, image} <- image_block(path, content_type),
         {:ok, body} <- request(body(prompt, facts, image, schema, effort)) do
      answer(body)
    end
  end

  defp body(prompt, facts, image, schema, effort) do
    text = Enum.map_join(facts, "\n", fn {label, value} -> "#{label}: #{value}" end)

    %{
      model: @model,
      max_tokens: 4000,
      fallbacks: "default",
      system: prompt,
      output_config: %{effort: effort, format: %{type: "json_schema", schema: schema}},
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
