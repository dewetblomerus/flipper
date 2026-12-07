defmodule Flipper.Photos.GroundingDino do
  @moduledoc """
  Finds the product box with local Grounding DINO, and renders edits with Pillow.
  """

  @behaviour Flipper.Photos.Editor

  @edit_keys [:left, :top, :width, :height, :brightness_percent, :rotation]

  @impl true
  def subject_box(input, title)
      when is_binary(input) and (is_binary(title) or is_nil(title)) do
    case python("photo_edit.py", [input, title || ""]) do
      {out, 0} -> decode_box(out)
      {out, status} -> {:error, "photo edit exited #{status}: #{String.trim(out)}"}
    end
  end

  @impl true
  def render(input, output, edit) when is_binary(input) and is_binary(output) do
    numbers = Enum.map(@edit_keys, &Integer.to_string(Map.fetch!(edit, &1)))

    case python("photo_render.py", [input, output | numbers]) do
      {_out, 0} -> :ok
      {out, status} -> {:error, "photo render exited #{status}: #{String.trim(out)}"}
    end
  end

  defp python(script, args) do
    python = Application.fetch_env!(:flipper, :photo_edit_python)
    path = Application.app_dir(:flipper, "priv/#{script}")

    System.cmd(python, [path | args], stderr_to_stdout: true)
  end

  defp decode_box(out) do
    json = out |> String.split("\n", trim: true) |> List.last()

    case Jason.decode(json || "") do
      {:ok, %{"left" => left, "top" => top, "width" => width, "height" => height}}
      when is_integer(left) and is_integer(top) and is_integer(width) and is_integer(height) ->
        {:ok, %{left: left, top: top, width: width, height: height}}

      _ ->
        {:error, "photo edit returned #{String.trim(out)}"}
    end
  end
end
