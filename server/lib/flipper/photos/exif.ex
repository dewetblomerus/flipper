defmodule Flipper.Photos.Exif do
  @moduledoc """
  Reads when a photo was taken from its EXIF data.
  """

  @exif_ifd 0x8769
  @date_time_original 0x9003
  @offset_time_original 0x9011
  @sub_sec_time_original 0x9291

  @doc """
  The capture time in UTC, or nil. A time without an offset is read as UTC.
  """
  def captured_at(path) do
    data = File.read!(path)

    case :binary.match(data, ["Exif\0\0II*\0", "Exif\0\0MM\0*"]) do
      {start, _length} -> parse(binary_part(data, start + 6, byte_size(data) - start - 6))
      :nomatch -> nil
    end
  end

  defp parse(
         <<order::binary-size(2), _magic::binary-size(2), first::binary-size(4), _::binary>> =
           tiff
       ) do
    endian = if order == "II", do: :little, else: :big

    with %{@exif_ifd => {_count, pointer}} <- entries(tiff, uint(first, endian), endian),
         exif = entries(tiff, uint(pointer, endian), endian),
         <<year::binary-size(4), ":", month::binary-size(2), ":", day::binary-size(2), " ",
           time::binary-size(8)>> <- text(tiff, exif[@date_time_original], endian),
         fraction = fraction(text(tiff, exif[@sub_sec_time_original], endian)),
         offset = offset(text(tiff, exif[@offset_time_original], endian)),
         {:ok, taken, _seconds} <-
           DateTime.from_iso8601("#{year}-#{month}-#{day}T#{time}.#{fraction}#{offset}") do
      taken
    else
      _ -> nil
    end
  end

  defp parse(_tiff), do: nil

  # An image file directory: a count, then 12 bytes per tag.
  defp entries(tiff, offset, endian) do
    with <<_::binary-size(^offset), count::binary-size(2), rest::binary>> <- tiff,
         size = uint(count, endian) * 12,
         <<table::binary-size(^size), _::binary>> <- rest do
      for <<tag::binary-size(2), _type::binary-size(2), count::binary-size(4),
            value::binary-size(4) <- table>>,
          into: %{} do
        {uint(tag, endian), {uint(count, endian), value}}
      end
    else
      _ -> %{}
    end
  end

  # Text of up to 4 bytes sits in the entry. Longer text sits where the entry points.
  defp text(_tiff, nil, _endian), do: nil

  defp text(_tiff, {count, value}, _endian) when count <= 4 do
    value |> binary_part(0, count) |> trim()
  end

  defp text(tiff, {count, value}, endian) do
    offset = uint(value, endian)

    case tiff do
      <<_::binary-size(^offset), text::binary-size(^count), _::binary>> -> trim(text)
      _ -> nil
    end
  end

  defp trim(text), do: text |> :binary.split(<<0>>) |> hd() |> String.trim()

  defp uint(bytes, endian), do: :binary.decode_unsigned(bytes, endian)

  defp fraction(digits), do: (digits || "") |> String.pad_trailing(6, "0") |> String.slice(0, 6)

  defp offset(<<sign, _::binary-size(5)>> = offset) when sign in [?+, ?-], do: offset
  defp offset(_offset), do: "Z"
end
