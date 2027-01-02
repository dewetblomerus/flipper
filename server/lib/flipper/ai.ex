defmodule Flipper.Ai do
  @moduledoc """
  Asks Claude about a photo, and about facts on its draft. Each answer follows a JSON
  schema.
  """

  alias Vix.Vips.Image
  alias Vix.Vips.Operation

  @url "https://api.anthropic.com/v1/messages"
  @model "claude-sonnet-5-6"
  @small_model "claude-haiku-5-5"
  # The API takes 10 MB of base64, which is 7.5 MB of file, and 8000px a side.
  @max_bytes 7_500_000
  @max_side 8000
  # Claude scales a larger photo down to this.
  @shrunk_side 2576
  # Keeps a request with many photos under the API's 32 MB.
  @set_side 1568
  @image_types ~w(image/jpeg image/png image/gif image/webp)

  @doc """
  Chooses one of `titles`, personalizes it, and guesses the item's categories. Returns
  `{:ok, answer}` with `"title"`, `"personalization"`, `"ebay_category"`, and
  `"poshmark_category"`, or `{:error, message}`.
  """
  def describe(prompt, facts, photo, titles) do
    # In this order, so Claude chooses before it writes.
    schema =
      ordered_object(
        title: %{type: "string", enum: titles},
        personalization: %{type: "string"},
        ebay_category: %{type: "string"},
        poshmark_category: %{type: "string"}
      )

    case ask(prompt, facts, photo, schema, "medium") do
      {:ok,
       %{
         "title" => title,
         "personalization" => text,
         "ebay_category" => ebay,
         "poshmark_category" => poshmark
       } = answer}
      when is_binary(text) and text != "" and is_binary(ebay) and is_binary(poshmark) ->
        if title in titles,
          do: {:ok, %{answer | "personalization" => String.trim(text)}},
          else: {:error, "Claude chose #{inspect(title)}"}

      {:ok, _answer} ->
        {:error, "Claude didn't describe the item"}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Answers each of `properties`, a list of `{name, JSON schema}`, about the item, from one
  photo or a list of them. Returns `{:ok, answers}` or `{:error, message}`.
  """
  def answer(prompt, facts, photos, properties),
    do: ask(prompt, facts, photos, ordered_object(properties), "low")

  @doc """
  Like `answer/4`, for an easy choice, which the small model makes.
  """
  def choose(prompt, facts, photo, properties),
    do: ask(prompt, facts, photo, ordered_object(properties), "low", @small_model)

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

  @doc """
  Says whether the photo is a sticky note, and reads it. Returns `{:ok, answer}` with
  `"has_note"`, `"note_text"`, `"sku"`, `"price"`, and `"condition"`, or
  `{:error, message}`.
  """
  def read_note(prompt, photo) do
    schema =
      object(
        has_note: %{type: "boolean"},
        note_text: nullable("string"),
        sku: nullable("string"),
        price: nullable("number"),
        condition: nullable("string")
      )

    case ask(prompt, [], photo, schema, "low", @small_model) do
      {:ok, %{"has_note" => has_note} = answer} when is_boolean(has_note) -> {:ok, answer}
      {:ok, _answer} -> {:error, "Claude didn't say whether the photo is a note"}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Writes a listing title from an item's photos. Returns `{:ok, title}` or
  `{:error, message}`.
  """
  def write_title(prompt, facts, photos) do
    schema = object(title: %{type: "string"})

    with {:ok, images} <- image_blocks(photos, @set_side, @set_side),
         {:ok, body} <- request(body(prompt, facts, images, schema, "low", @model)),
         {:ok, %{"title" => title}} when is_binary(title) <- answer(body),
         title when title != "" <- String.trim(title) do
      {:ok, title}
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, "Claude wrote no title"}
    end
  end

  defp nullable(type), do: %{anyOf: [%{type: type}, %{type: "null"}]}

  defp object(properties) do
    %{
      type: "object",
      properties: Map.new(properties),
      required: Enum.map(properties, fn {name, _type} -> to_string(name) end),
      additionalProperties: false
    }
  end

  defp ordered_object(properties) do
    %{object(properties) | properties: Jason.OrderedObject.new(properties)}
  end

  defp ask(prompt, facts, photos, schema, effort, model \\ @model) do
    # A set of photos is sent smaller, to fit one request.
    {max_side, shrunk_side} =
      if is_list(photos), do: {@set_side, @set_side}, else: {@max_side, @shrunk_side}

    with {:ok, images} <- image_blocks(List.wrap(photos), max_side, shrunk_side),
         {:ok, body} <- request(body(prompt, facts, images, schema, effort, model)) do
      answer(body)
    end
  end

  defp body(prompt, facts, images, schema, effort, model) do
    %{
      model: model,
      max_tokens: 4000,
      system: prompt,
      output_config: %{effort: effort, format: %{type: "json_schema", schema: schema}},
      messages: [
        %{role: "user", content: images ++ text_blocks(facts)}
      ]
    }
    |> put_fallbacks(model)
  end

  # Haiku has no server-side fallback.
  defp put_fallbacks(body, @model), do: Map.put(body, :fallbacks, "default")
  defp put_fallbacks(body, _model), do: body

  # The API refuses an empty text block.
  defp text_blocks([]), do: []

  defp text_blocks(facts) do
    text = Enum.map_join(facts, "\n", fn {label, value} -> "#{label}: #{value}" end)
    [%{type: "text", text: text}]
  end

  defp image_blocks(photos, max_side, shrunk_side) do
    photos
    |> Enum.reduce_while({:ok, []}, fn {path, type}, {:ok, blocks} ->
      case image_block(path, type, max_side, shrunk_side) do
        {:ok, block} -> {:cont, {:ok, blocks ++ [block]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp image_block(path, type, max_side, shrunk_side) when type in @image_types do
    with {:ok, data} <- read(path),
         {:ok, data, type} <- fit(data, type, max_side, shrunk_side) do
      {:ok,
       %{
         type: "image",
         source: %{type: "base64", media_type: type, data: Base.encode64(data)}
       }}
    end
  end

  defp image_block(_path, type, _max_side, _shrunk_side),
    do: {:error, "Claude can't read #{type} photos"}

  defp read(path) do
    case File.read(path) do
      {:ok, data} -> {:ok, data}
      {:error, reason} -> {:error, "photo unreadable: #{:file.format_error(reason)}"}
    end
  end

  # A photo over the limits is sent as a smaller JPEG. The file stays as it is.
  defp fit(data, type, max_side, shrunk_side) do
    if too_large?(data, max_side), do: shrink(data, shrunk_side), else: {:ok, data, type}
  end

  defp too_large?(data, _max_side) when byte_size(data) > @max_bytes, do: true

  # An unreadable header is left for the API to judge.
  defp too_large?(data, max_side) do
    case Image.new_from_buffer(data) do
      {:ok, image} -> max(Image.width(image), Image.height(image)) > max_side
      {:error, _reason} -> false
    end
  end

  # The thumbnail is turned upright, as the photo's EXIF orientation says.
  defp shrink(data, side) do
    with {:ok, image} <-
           Operation.thumbnail_buffer(data, side,
             height: side,
             size: :VIPS_SIZE_DOWN
           ),
         {:ok, jpeg} <- Image.write_to_buffer(image, ".jpg[Q=85]") do
      {:ok, jpeg, "image/jpeg"}
    else
      {:error, reason} -> {:error, "photo couldn't be shrunk: #{reason}"}
    end
  end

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

  defp answer(%{"stop_reason" => "schema_enforcement_failed"}),
    do: {:error, "Claude's answer didn't match the schema"}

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
