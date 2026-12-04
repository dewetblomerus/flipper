import os
import sys

from PIL import Image

TURNS = {90: Image.Transpose.ROTATE_270, 180: Image.Transpose.ROTATE_180, 270: Image.Transpose.ROTATE_90}


def main() -> None:
    path = sys.argv[1]
    degrees = int(sys.argv[2])

    if degrees not in TURNS:
        sys.exit(f"cannot rotate {degrees} degrees")

    scratch = f"{path}.rotating"

    with Image.open(path) as image:
        image.transpose(TURNS[degrees]).save(scratch, "PNG")

    os.replace(scratch, path)


if __name__ == "__main__":
    main()
