import os
import sys

from PIL import Image, ImageEnhance

# Degrees are clockwise. Pillow names its turns counterclockwise.
TURNS = {90: Image.Transpose.ROTATE_270, 180: Image.Transpose.ROTATE_180, 270: Image.Transpose.ROTATE_90}


def main() -> None:
    source, dest = sys.argv[1:3]
    left, top, width, height, percent, degrees = map(int, sys.argv[3:])

    with Image.open(source) as image:
        edit = image.convert("RGB").crop((left, top, left + width, top + height))

    edit = ImageEnhance.Brightness(edit).enhance(percent / 100)

    if degrees:
        edit = edit.transpose(TURNS[degrees])

    scratch = f"{dest}.rendering"
    edit.save(scratch, "PNG")
    os.replace(scratch, dest)


if __name__ == "__main__":
    main()
