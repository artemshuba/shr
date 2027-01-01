# HD Textures

High-resolution textures for streets, buildings and Café 5to2. They are upscaled with AI and kept close to the original.

![Harry in front of a house, original and HD](../../docs/images/hd-textures.jpg)

*Left: original. Right: HD.*

The textures are a [separate download](https://github.com/artemshuba/shr-hd-textures), with more screenshots there. What the pack does not cover yet looks as on the disc.

## Install

1. Download the zip from [Releases](https://github.com/artemshuba/shr-hd-textures/releases).
2. In SHR, open **OPTION → Mods → Install Texture Pack** and choose the zip.

New versions install the same way. To install by hand, put the folder `HD Textures` into `~/Library/Application Support/SHR/Mods/` and start SHR again.

## The pack

```text
HD Textures/
  mod.json              {"id": "hd-textures", "name": "HD Textures", "format": 1, "version": "0.1"}
  Streets/              Pictures for the road, curb and sidewalk
    Atlases/            Repainted pages, with index.json and town.json
  Rooms/                Patterns and prints for the café
    Interior/ CafeProps/ Prints/ Atlases/
```

[TexturePackInstaller](../TexturePackInstaller.swift) puts the pack in its place, and [TexturePack](../TexturePack.swift) finds it by the `id`. The `format` goes up when SHR can no longer read older packs, the `version` with every release of the pictures. A pack holds only data, never code or anything read from the disc.

[make_pack.py](Tools/make_pack.py) gathers a pack from a folder with artwork, and a test checks that no picture is missing or broken:

```sh
python3 Mods/HDTextures/Tools/make_pack.py <art folder> 0.1 <output folder>
SHR_PACKS=<output folder> swift test --filter InstalledPackTests
```

Some repairs of the shader belong to one version of a picture. [PageRepair](PageRepair.swift) names those files, so check it when a page gets a new version. [Street materials](MATERIALS.md) describes the tables for the road and how to add a surface.
