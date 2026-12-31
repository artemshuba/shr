#!/usr/bin/env python3
"""Gathers the finished pictures of HD Textures into a pack that players can install.

    python3 Mods/HDTextures/Tools/make_pack.py <art folder> <version> <output folder>

Reads `Street/Local` and `Rooms/Local` of the art folder and leaves them as they are. Writes the folder `HD Textures`
and a zip of it. Takes only the pictures that an index or the game names, and turns raw pixels into PNG. Needs Pillow.
"""
import json
import shutil
import sys
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image

# The numbers that `TexturePack.swift` checks.
PACK_ID, FORMAT = "hd-textures", 1
NAME = "HD Textures"

STREET_PICTURES = [
    "Asphalt.png", "Asphalt-Upscaled.png", "Asphalt-Color.png", "Asphalt-Height.png", "Asphalt-Normal.png",
    "Asphalt-ORM.png", "Curb.png", "Curb-Wear.png", "Curb-Height.png", "Sidewalk.png", "Atlases/BG_ETC-v1.png",
]
STREET_INDEXES = ["Atlases/index.json", "Atlases/town.json"]
ROOM_PICTURES = ["CafeMaterials.png", "Study-v1.png"]
# Raw pictures without an index, and their size in pixels.
ROOM_RAW = {
    "Panelling": (3584, 4096), "Prints/Band": (512, 736), "Prints/Field": (512, 1120), "Prints/Panel": (768, 640),
    "Prints/Cabinet": (1600, 512),
}
ROOM_COLLECTIONS = ["Interior", "CafeProps"]


def copy(source: Path, target: Path) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)


def convert(source: Path, target: Path, size: tuple[int, int]) -> None:
    """The game never reads the fourth byte of a pixel, so the PNG goes without it."""
    data = source.read_bytes()
    if len(data) != 4 * size[0] * size[1]:
        raise ValueError(f"{source} does not hold {size[0]} x {size[1]} pixels")
    target.parent.mkdir(parents=True, exist_ok=True)
    picture = Image.frombytes("RGBA", size, data)
    Image.merge("RGB", picture.split()[:3]).save(target, compress_level=6)


def write(value: object, target: Path) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(value, separators=(",", ":")) + "\n")


def jobs(art: Path, pack: Path):
    """Every picture as a function with its arguments. Writes the indexes at once."""
    streets, rooms = art / "Street/Local", art / "Rooms/Local"
    names = set(STREET_PICTURES)
    for index in STREET_INDEXES:
        sheets = json.loads((streets / index).read_text())
        write(sheets, pack / "Streets" / index)
        names.update(f"Atlases/{sheet['file']}" for sheet in sheets)
    for name in sorted(names):
        yield copy, streets / name, pack / "Streets" / name

    for name in ROOM_PICTURES:
        yield copy, rooms / name, pack / "Rooms" / name
    for name, size in ROOM_RAW.items():
        yield convert, rooms / f"{name}.rgba", pack / "Rooms" / f"{name}.png", size
    for folder in ROOM_COLLECTIONS:
        pictures = json.loads((rooms / folder / "index.json").read_text())
        write(pictures, pack / "Rooms" / folder / "index.json")
        for picture in pictures:
            name = f"{folder}/{picture['page']}-{picture['index']}"
            size = (picture["width"], picture["height"])
            yield convert, rooms / f"{name}.rgba", pack / "Rooms" / f"{name}.png", size
    sheets = json.loads((rooms / "Atlases/index.json").read_text())
    for sheet in sheets:
        target = Path(sheet["file"]).with_suffix(".png")
        source = rooms / "Atlases" / sheet["file"]
        yield convert, source, pack / "Rooms/Atlases" / target, (sheet["side"], sheet["side"])
        sheet["file"] = target.name
    write(sheets, pack / "Rooms/Atlases/index.json")


def main() -> None:
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    art, version, output = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3])
    pack = output / NAME
    if pack.exists():
        sys.exit(f"{pack} is already there. Move it away first.")

    with ThreadPoolExecutor() as pool:
        for task in [pool.submit(*job) for job in jobs(art, pack)]:
            task.result()
    write({"id": PACK_ID, "name": NAME, "format": FORMAT, "version": version}, pack / "mod.json")

    archive = output / f"SHR-HD-Textures-{version}.zip"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_STORED) as file:
        for path in sorted(pack.rglob("*")):
            if path.is_file():
                file.write(path, path.relative_to(output))
    print(f"{archive}: {archive.stat().st_size / 1e6:.0f} MB")


if __name__ == "__main__":
    main()
