defmodule Flipper.Nifty do
  @moduledoc """
  The web app's Nifty sign-in. A refused sign-in is saved with it, and nothing more is sent
  until a person reconnects.
  """

  alias Flipper.Nifty.{Mcp, OAuth, Store}
  alias Flipper.Workers.AlertNiftyReconnect

  @topic "nifty"
  @check_tool "get_account_settings"

  @doc """
  Sends `:nifty_changed` to the caller when the sign-in changes.
  """
  def subscribe, do: Phoenix.PubSub.subscribe(Flipper.PubSub, @topic)

  @doc """
  `{:connected, signed_in_at}`, `{:refused, reason}`, or `:disconnected`.
  """
  def status do
    case Store.read_session() do
      {:ok, %{"refused" => reason}} -> {:refused, reason}
      {:ok, session} -> {:connected, DateTime.from_unix!(session["signed_in_at"])}
      {:error, _reason} -> :disconnected
    end
  end

  @doc """
  Returns the sign-in URL with what `finish_sign_in/2` needs.
  """
  def start_sign_in(redirect_uri), do: OAuth.start(redirect_uri)

  @doc """
  Saves the sign-in Nifty's redirect brings back.
  """
  def finish_sign_in(pending, params) do
    with {:ok, session} <- OAuth.locked(fn -> OAuth.finish(pending, params) end) do
      broadcast()
      {:ok, session}
    end
  end

  @doc """
  Makes one read call with the saved sign-in, which finds a dead one. Without a working
  sign-in it sends nothing.
  """
  def check do
    case status() do
      {:connected, _since} -> read()
      _ -> :ok
    end
  end

  defp read do
    with {:ok, token} <- access_token(),
         {:ok, client} <- Mcp.connect(token),
         {:ok, _result} <- Mcp.call_tool(client, @check_tool, %{}) do
      :ok
    else
      # `access_token/0` has saved its own refusal.
      {:error, :refused} -> :ok
      {:error, {:refused, reason}} -> refuse(reason)
      {:error, reason} -> {:error, reason}
    end
  end

  defp access_token do
    OAuth.locked(fn ->
      case OAuth.session() do
        {:ok, session, _how} ->
          {:ok, session["access_token"]}

        {:error, {:refused, reason}} ->
          save_refusal(reason)
          {:error, :refused}

        {:error, reason} ->
          {:error, reason}
      end
    end)
  end

  defp refuse(reason), do: OAuth.locked(fn -> save_refusal(reason) end)

  # Inside the lock. Only the first refusal of a sign-in alerts.
  defp save_refusal(reason) do
    with {:ok, session} when not is_map_key(session, "refused") <- Store.read_session() do
      Store.write_session(Map.put(session, "refused", reason))
      Oban.insert!(AlertNiftyReconnect.new(%{}))
      broadcast()
    end

    :ok
  end

  defp broadcast, do: Phoenix.PubSub.broadcast(Flipper.PubSub, @topic, :nifty_changed)
end
