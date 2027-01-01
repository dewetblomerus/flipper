defmodule FlipperWeb.PhotoComponents do
  @moduledoc """
  Photo details shared by the photo pages.
  """

  use FlipperWeb, :html

  @doc """
  What a photo was read as. Retry sends `retry` with the photo's id.
  """
  attr :photo, Flipper.Photos.Photo, required: true

  def classification(%{photo: %{classification_error: error}} = assigns) when is_binary(error) do
    ~H"""
    <p class="text-error">{@photo.classification_error}</p>
    <.button id={"retry-#{@photo.id}"} phx-click="retry" phx-value-id={@photo.id}>Retry</.button>
    """
  end

  def classification(%{photo: %{has_note: nil}} = assigns), do: ~H"Reading"
  def classification(%{photo: %{has_note: false}} = assigns), do: ~H"Item"

  def classification(assigns) do
    ~H"""
    <p class="font-semibold">Note</p>
    <p class="whitespace-pre-line">{@photo.note_text}</p>
    <dl>
      <div :for={{label, value} <- details(@photo)}>
        <dt class="inline">{label}:</dt>
        <dd class="inline">{value}</dd>
      </div>
    </dl>
    """
  end

  defp details(photo) do
    [
      {"SKU", photo.note_sku},
      {"Price", photo.note_price && dollars(photo.note_price)},
      {"Condition", photo.note_condition}
    ]
    |> Enum.filter(fn {_label, value} -> value end)
  end

  defp dollars(price), do: "$" <> (price |> Decimal.round(2) |> Decimal.to_string(:normal))
end
