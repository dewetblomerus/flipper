defmodule Flipper.Photos.ExifTest do
  use ExUnit.Case, async: true

  alias Flipper.ExifJpeg
  alias Flipper.Photos.Exif

  @moduletag :tmp_dir

  defp captured_at(dir, data) do
    path = Path.join(dir, "photo.jpg")
    File.write!(path, data)
    Exif.captured_at(path)
  end

  test "reads the capture time with its fraction and offset", %{tmp_dir: dir} do
    jpeg = ExifJpeg.build("2026:12:31 15:30:12", sub_sec: "045", offset: "-07:00")

    assert captured_at(dir, jpeg) == ~U[2026-12-31 22:30:12.045000Z]
  end

  test "reads big-endian data without an offset as UTC", %{tmp_dir: dir} do
    jpeg = ExifJpeg.build("2026:12:31 15:30:12", endian: :big)

    assert captured_at(dir, jpeg) == ~U[2026-12-31 15:30:12.000000Z]
  end

  test "is nil without readable EXIF data", %{tmp_dir: dir} do
    jpeg = ExifJpeg.build("2026:12:31 15:30:12")

    assert captured_at(dir, "not a photo") == nil
    assert captured_at(dir, ExifJpeg.build("    :  :     :  :  ")) == nil
    assert captured_at(dir, binary_part(jpeg, 0, 40)) == nil
  end
end
