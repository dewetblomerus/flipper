defmodule FlipperWeb.EbayCookieController do
  @moduledoc """
  Saves the eBay cookie the browser extension sends, and tells it when to reload the
  Seller Hub drafts page.
  """

  use FlipperWeb, :controller

  alias Flipper.Ebay.Sync
  alias Flipper.Ebay.TabReload

  def create(conn, params) do
    with :ok <- authorize(conn),
         cookie when is_binary(cookie) <- params["ebay_cookie"],
         :ok <- Sync.save_cookie(cookie) do
      send_resp(conn, 204, "")
    else
      :unauthorized -> send_resp(conn, 401, "")
      _invalid -> send_resp(conn, 422, "")
    end
  end

  def reload(conn, _params) do
    case authorize(conn) do
      :ok -> json(conn, %{reload: TabReload.claim()})
      :unauthorized -> send_resp(conn, 401, "")
    end
  end

  defp authorize(conn) do
    with token when is_binary(token) and token != "" <-
           Application.get_env(:flipper, :extension_token),
         ["Bearer " <> given] <- get_req_header(conn, "authorization"),
         true <- Plug.Crypto.secure_compare(given, token) do
      :ok
    else
      _ -> :unauthorized
    end
  end
end
