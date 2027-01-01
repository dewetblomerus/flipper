defmodule FlipperWeb.PhotoController do
  use FlipperWeb, :controller

  alias Flipper.Photos

  def original(conn, %{"id" => id}) do
    case Photos.photo_file(Photos.get_photo!(id)) do
      {:ok, path, type} ->
        conn
        |> put_resp_content_type(type)
        |> send_file(200, path)

      :error ->
        send_resp(conn, 404, "Not found")
    end
  end
end
