defmodule Flipper.Ebay.TabReload do
  @moduledoc """
  Decides when the browser extension reloads the Seller Hub drafts page: while a cookie is
  needed, at most once every 5 minutes. A marker file beside the cookie holds the last time,
  for every server on the machine.
  """

  alias Flipper.Ebay.Session

  @cooldown_s 300

  @doc """
  Returns true when the extension reloads now, and starts the next wait.
  """
  def claim do
    if Session.status() != :ok and cooled_down?() do
      File.mkdir_p!(Path.dirname(marker()))
      File.touch!(marker())
      true
    else
      false
    end
  end

  defp cooled_down? do
    case File.stat(marker(), time: :posix) do
      {:ok, %{mtime: last}} -> System.os_time(:second) - last >= @cooldown_s
      {:error, _reason} -> true
    end
  end

  defp marker do
    Application.fetch_env!(:flipper, :ebay_cookie_path) <> ".reloaded"
  end
end
