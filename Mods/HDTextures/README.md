# HD Textures

Sharper pictures in place of the textures of the disc. The aim is the same town with more detail, not a new design: colors, stains, signs and layout stay those of the original.

![The Horned Moon Dance sign from the disc and with HD Textures](../../docs/images/hd-textures.jpg)

*Left: the disc. Right: HD Textures.*

The code is part of SHR. The pictures are a separate pack, because they are large and still being made.

## Install

1. Download `SHR-HD-Textures-<version>.zip` from the [releases of the pack](https://github.com/artemshuba/shr-hd-textures/releases) and unpack it.
2. Put the folder `HD Textures` into `~/Library/Application Support/SHR/Mods/`. In Finder, **Go → Go to Folder** opens that place. Create `Mods` if it is missing.
3. Start SHR again and turn on **OPTION → Mods → HD Textures**.

To update, replace the folder. Without a pack the switch is gray and the game shows the textures of the disc. The same happens to every surface that a pack has no picture for.

## Progress

Version 0.1 of the pack covers the beginning of the game:

| Place | State |
| --- | --- |
| Crash site and the first streets | Mostly done, 18 pages |
| Alley and the nightmare | Mostly done, 7 pages |
| Café 5to2 | Done: all 55 palettes of the room, its things and the view outside |
| Old Silent Hill | Begun: 57 of 170 pages have at least one new picture |
| School, hospital, sewers, resort area, the other world | Not begun |
| Harry, other characters and monsters | Not begun, as on the disc |

A page is a sheet of up to 256 × 256 texels with several surfaces and palettes. A page that counts here can still have parts from the disc, such as small lettering that a repaint would change.

## How the pictures are made

The pictures are repaints of the original textures by an image model, one page at a time, with the original as the reference. Each is then checked against the disc: the outline, the colors and the lettering have to match. Where a repaint invents or loses something, a mask keeps the texture of the disc, or a new version replaces it.

## The pack

```text
HD Textures/
  mod.json              {"id": "hd-textures", "name": "HD Textures", "format": 1, "version": "0.1"}
  Streets/              Pictures for the road, curb and sidewalk
    Atlases/            Repainted pages, with index.json and town.json
  Rooms/                Patterns and prints for the café
    Interior/ CafeProps/ Prints/ Atlases/
```

[TexturePack](../TexturePack.swift) finds the pack by the `id`. The `format` goes up when SHR can no longer read older packs, the `version` with every release of the pictures. A pack holds only data, never code or anything read from the disc.

[make_pack.py](Tools/make_pack.py) gathers a pack from a folder with artwork, and a test checks that no picture is missing or broken:

```sh
python3 Mods/HDTextures/Tools/make_pack.py <art folder> 0.1 <output folder>
SHR_PACKS=<output folder> swift test --filter InstalledPackTests
```

Some repairs of the shader belong to one version of a picture. [PageRepair](PageRepair.swift) names those files, so check it when a page gets a new version. [Street materials](MATERIALS.md) describes the tables for the road and how to add a surface.
