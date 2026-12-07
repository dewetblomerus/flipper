defmodule Flipper.Photos.FakeEditor do
  @moduledoc """
  Reports a fixed subject box, and writes each render's source and edit into the file.
  """

  @behaviour Flipper.Photos.Editor

  @impl true
  def subject_box(input, _title) do
    send(self(), {:photo_cropped, input})
    {:ok, %{left: 1, top: 2, width: 3, height: 4}}
  end

  @impl true
  def render(input, output, edit) do
    values = [
      Path.basename(input),
      edit.left,
      edit.top,
      edit.width,
      edit.height,
      edit.brightness_percent,
      edit.rotation
    ]

    File.write!(output, Enum.join(values, " "))
  end
end
