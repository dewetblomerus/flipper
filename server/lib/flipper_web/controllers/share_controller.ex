defmodule FlipperWeb.ShareController do
  @moduledoc """
  Receives photos shared to the installed app, and confirms how many were saved.
  """

  use FlipperWeb, :controller

  alias Flipper.Photos

  plug :refuse_other_sites when action == :create

  def create(conn, params) do
    uploads = for %Plug.Upload{} = upload <- List.wrap(params["photos"]), do: upload
    saved = length(Photos.save_uploads(uploads))

    conn
    |> put_status(:see_other)
    |> redirect(to: ~p"/share?#{[saved: saved, skipped: length(uploads) - saved]}")
  end

  def show(conn, params) do
    render(conn, :show, saved: count(params["saved"]), skipped: count(params["skipped"]))
  end

  # A share says "none". Another website's form says otherwise.
  defp refuse_other_sites(conn, _opts) do
    case get_req_header(conn, "sec-fetch-site") do
      [site] when site in ["cross-site", "same-site"] ->
        conn |> send_resp(403, "Forbidden") |> halt()

      _ ->
        conn
    end
  end

  defp count(value) do
    case Integer.parse(value || "") do
      {count, ""} when count >= 0 -> count
      _ -> 0
    end
  end
end
