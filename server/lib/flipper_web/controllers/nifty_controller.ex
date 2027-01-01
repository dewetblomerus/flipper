defmodule FlipperWeb.NiftyController do
  @moduledoc """
  Sends the browser to Nifty to sign in, and receives it back. The session holds the
  sign-in in progress, so only the browser that started it can finish it.
  """

  use FlipperWeb, :controller

  alias Flipper.Nifty

  def connect(conn, _params) do
    case Nifty.start_sign_in(url(~p"/nifty/callback")) do
      {:ok, pending} ->
        conn
        |> put_session(:nifty_sign_in, Map.delete(pending, :url))
        |> redirect(external: pending.url)

      {:error, reason} ->
        conn |> put_flash(:error, reason) |> redirect(to: ~p"/nifty")
    end
  end

  def callback(conn, params) do
    pending = get_session(conn, :nifty_sign_in)

    conn
    |> delete_session(:nifty_sign_in)
    |> report(finish(pending, params))
    |> redirect(to: ~p"/nifty")
  end

  defp finish(nil, _params), do: {:error, "No sign-in was in progress. Connect again."}
  defp finish(pending, params), do: Nifty.finish_sign_in(pending, params)

  defp report(conn, {:ok, %{"refresh_token" => token}}) when is_binary(token),
    do: put_flash(conn, :info, "Nifty connected.")

  defp report(conn, {:ok, _session}),
    do: put_flash(conn, :error, "Nifty sent no refresh token, so this sign-in will expire.")

  defp report(conn, {:error, reason}), do: put_flash(conn, :error, reason)
end
