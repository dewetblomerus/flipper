defmodule Flipper.ExifJpeg do
  @moduledoc """
  Builds the start of a JPEG whose EXIF data says when it was taken.
  """

  def build(taken, opts \\ []) do
    endian = Keyword.get(opts, :endian, :little)
    sub_sec = Keyword.get(opts, :sub_sec, "")
    offset = Keyword.get(opts, :offset, "")
    u16 = &encode(&1, 16, endian)
    u32 = &encode(&1, 32, endian)

    # Header, then IFD0 at 8 pointing to the Exif IFD at 26, whose text follows it at 68.
    date = taken <> <<0>>
    zone = offset <> <<0>>
    entry = fn tag, type, count, value -> [u16.(tag), u16.(type), u32.(count), value] end

    tiff = [
      if(endian == :little, do: "II", else: "MM"),
      u16.(42),
      u32.(8),
      u16.(1),
      entry.(0x8769, 4, 1, u32.(26)),
      u32.(0),
      u16.(3),
      entry.(0x9003, 2, byte_size(date), u32.(68)),
      entry.(0x9011, 2, byte_size(zone), u32.(68 + byte_size(date))),
      entry.(0x9291, 2, byte_size(sub_sec), String.pad_trailing(sub_sec, 4, <<0>>)),
      u32.(0),
      date,
      zone
    ]

    body = IO.iodata_to_binary(["Exif\0\0", tiff])
    <<0xFF, 0xD8, 0xFF, 0xE1, byte_size(body) + 2::16, body::binary, 0xFF, 0xD9>>
  end

  defp encode(value, bits, :little), do: <<value::little-size(bits)>>
  defp encode(value, bits, :big), do: <<value::big-size(bits)>>
end
