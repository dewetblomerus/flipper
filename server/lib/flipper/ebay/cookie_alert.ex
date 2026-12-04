defmodule Flipper.Ebay.CookieAlert do
  @moduledoc """
  Sends a Pushover notification once each time the app starts needing an eBay cookie.

  A marker file beside the cookie makes every server on the machine agree on once. A saved
  cookie removes it. A failed send removes it too, so the next change retries.
  """

  use GenServer

  alias Flipper.Ebay.Session
  alias Flipper.Pushover

  require Logger

  @title "Flipper needs an eBay cookie"

  @doc """
  Options: `:token` and `:user` for Pushover, `:req_options`, `:name`.
  """
  def start_link(opts) do
    {name, opts} = Keyword.pop(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @impl true
  def init(opts) do
    Session.subscribe()
    {:ok, Keyword.take(opts, [:token, :user, :req_options]), {:continue, :check}}
  end

  @impl true
  def handle_continue(:check, opts), do: {:noreply, check(opts)}

  @impl true
  def handle_info(:ebay_session_changed, opts), do: {:noreply, check(opts)}

  defp check(opts) do
    case message() do
      nil -> File.rm(marker())
      message -> if claim(), do: alert(message, opts)
    end

    opts
  end

  defp message do
    case Session.status() do
      :ok -> nil
      :missing -> "No eBay cookie is saved."
      :rejected -> rejected_message(Session.rejection())
    end
  end

  defp rejected_message(%{error: error}), do: "eBay rejected the cookie: #{error}"
  defp rejected_message(nil), do: "eBay rejected the cookie."

  # Creating the file is atomic, so one server wins.
  defp claim do
    File.mkdir_p!(Path.dirname(marker()))

    case File.open(marker(), [:write, :exclusive]) do
      {:ok, file} ->
        File.close(file)
        true

      {:error, :eexist} ->
        false

      {:error, reason} ->
        Logger.warning("Cookie alert marker failed: #{:file.format_error(reason)}")
        false
    end
  end

  defp alert(message, opts) do
    with {:error, reason} <- Pushover.notify(@title, message, opts) do
      File.rm(marker())
      Logger.warning("Cookie alert failed: #{reason}")
    end
  end

  defp marker do
    Application.fetch_env!(:flipper, :ebay_cookie_path) <> ".alerted"
  end
end
