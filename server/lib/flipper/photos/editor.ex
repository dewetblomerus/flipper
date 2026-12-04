defmodule Flipper.Photos.Editor do
  @moduledoc """
  Crops a photo to its subject, brightens it, and reports that box in original pixels.
  Turns a saved edit a quarter turn clockwise, in place.
  """

  @callback crop(input :: String.t(), output :: String.t(), title :: String.t() | nil) ::
              {:ok, map()} | {:error, term()}

  @callback rotate(path :: String.t(), degrees :: 90 | 180 | 270) :: :ok | {:error, term()}
end
