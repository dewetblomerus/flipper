defmodule FlipperWeb.ShareHTML do
  use FlipperWeb, :html

  def show(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>{photos(@saved)} saved</.header>
      <p :if={@skipped > 0} class="text-error">
        {photos(@skipped)} skipped: not a JPEG, PNG, WebP, or HEIC image.
      </p>
    </Layouts.app>
    """
  end

  defp photos(1), do: "1 photo"
  defp photos(count), do: "#{count} photos"
end
