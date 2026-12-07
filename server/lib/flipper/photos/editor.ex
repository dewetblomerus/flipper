defmodule Flipper.Photos.Editor do
  @moduledoc """
  Finds a photo's subject box, and renders an edit from the original.

  An edit is the box (`left`, `top`, `width`, `height`, in original pixels),
  `brightness_percent`, and a clockwise `rotation` of 0, 90, 180, or 270.
  """

  @callback subject_box(input :: String.t(), title :: String.t() | nil) ::
              {:ok, map()} | {:error, term()}

  @callback render(input :: String.t(), output :: String.t(), edit :: map()) ::
              :ok | {:error, term()}
end
