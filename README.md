# SHR

SHR (Silent Hill Rebuild) is a port of the first Silent Hill, written in Swift on the [Atomic](https://github.com/artemshuba/Atomic) engine. Play it as it was, or with new lighting, shadows, effects and textures.

**The game is not included.** You need your own copy of the European PlayStation disc.

![Harry shoots at night, in the original look and in Enhanced](docs/images/night-fight.jpg)
![The motel, in the original look and in Enhanced](docs/images/motel.jpg)
![The other hospital, in the original look and in Enhanced](docs/images/other-hospital.jpg)

*Left: Original. Right: Enhanced.*

## What is in it

- The whole story, with its fights, riddles, cutscenes and endings. This is an early version, so expect bugs.
- **Original** graphics by default. **Enhanced** adds modern lighting, shadows and [mods](Mods/README.md): smoke, leaves, wind, a real sky and more. Each can be switched on its own.
- [HD Textures](https://github.com/artemshuba/shr-hd-textures/releases), a separate pack that is still growing. Install it with **OPTION → Mods → Install Texture Pack**.
- Modern movement and camera, if you want them.
- Saves at the save places of the original, and texts in English, German, French, Italian and Spanish.

## Play

You need a Mac with Apple silicon and macOS 27.

1. Download SHR from the [releases](https://github.com/artemshuba/shr/releases), unpack it and move `SHR.app` to Applications.
2. Open it. macOS refuses the first time, because the app is not notarized by Apple. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Choose the image of your disc when SHR asks for it. It has to be **SLES-01514** as a raw BIN or BIN.ECM. Other versions do not work.

[GitHub Actions](.github/workflows/release.yml) builds every release from the source in this repository, and GitHub signs a record of it. To check that your download is that build, run `gh attestation verify SHR-0.1.zip --repo artemshuba/shr` with the name of your file.

To build SHR yourself you need Xcode with Swift 6.4. Clone the repository, open `SHR.xcodeproj` and press ⌘R. Or run `./build-app.sh` and open `SHR.app`.

[Playing SHR](docs/PLAYING.md) has the controls and all options.

## Develop

Start with the [architecture](docs/ARCHITECTURE.md). It also covers [tests and the project file](docs/ARCHITECTURE.md#work-on-shr). [Mods](Mods/README.md#write-a-mod) explains how to write a mod.

## Credits and license

SHR follows the [Silent Hill decompilation](https://github.com/shdecompilations/silent-hill-decomp), which made this port possible. Like it, SHR is licensed under the [GPL, version 3](LICENSE).

Thanks also to [Silent Hill Museum](https://github.com/dreamingmoths/silent-hill-museum) for the formats of models and animations, [Memory of Alessa](https://github.com/dreamingmoths/memory-of-alessa) for the camera and fog of the later games, [psx-spx](https://psx-spx.consoledev.net) for the hardware of the PlayStation, and [PSn00bSDK](https://github.com/Lameguy64/PSn00bSDK) for its math tables.

SHR is written with the help of AI tools, with the decompilation as its reference.

This is a fan project without any connection to Konami, which owns Silent Hill. The screenshots are for illustration only.
