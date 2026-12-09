defmodule Flipper.Ebay.CookieAlert do
  @moduledoc """
  Sends a Pushover notification once each time the app needs an eBay cookie for a minute,
  time the extension has to save a new one.

  A marker file beside the cookie makes every server on the machine agree on once. A saved
  cookie removes it. A failed send removes it too, so the next change retries.
  """

  use GenServer

  alias Flipper.Ebay.Session
  alias Flipper.Pushover

  require Logger

  @title "Flipper needs an eBay cookie"
  @grace_ms :timer.minutes(1)

  @doc """
  Options: `:token` and `:user` for Pushover, `:req_options`, `:name`, `:grace_ms`.
  """
  def start_link(opts) do
    {name, opts} = Keyword.pop(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @impl true
  def init(opts) do
    Session.subscribe()

    state = %{
      pushover: Keyword.take(opts, [:token, :user, :req_options]),
      grace_ms: Keyword.get(opts, :grace_ms, @grace_ms),
      needed_since: nil
    }

    {:ok, state, {:continue, :check}}
  end

  @impl true
  def handle_continue(:check, state), do: {:noreply, check(state)}

  @impl true
  def handle_info(:ebay_session_changed, state), do: {:noreply, check(state)}

  def handle_info(:grace_over, state), do: {:noreply, check(state)}

  defp check(state) do
    case message() do
      nil ->
        File.rm(marker())
        %{state | needed_since: nil}

      message ->
        state = start_need(state)
        if waited?(state) and claim(), do: alert(message, state.pushover)
        state
    end
  end

  # A timer from an earlier need finds this one too young and does nothing.
  defp start_need(%{needed_since: nil, grace_ms: grace_ms} = state) do
    if grace_ms > 0, do: Process.send_after(self(), :grace_over, grace_ms)
    %{state | needed_since: System.monotonic_time(:millisecond)}
  end

  defp start_need(state), do: state

  defp waited?(%{needed_since: since, grace_ms: grace_ms}) do
    System.monotonic_time(:millisecond) - since >= grace_ms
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
