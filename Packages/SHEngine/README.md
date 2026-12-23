# SH Engine

A local Swift 6.4 package for macOS 27. It exposes two libraries that games can consume separately.

- **SHCore** provides the simulation clock, the update gate for pausing, animation playback and blending, timeline, camera poses, control axes, static collision queries and the character skin format. It has no target dependencies.
- **SHRendering** uses SHCore, AtomicBase and AtomicAnimation for scene updates, camera presentation, GPU-skinned characters and layered fog.

The manifest resolves Atomic from `../../../Atomic/main` relative to this directory. The package needs no game data. Each game owns its file formats, scripts, camera rules and visual presets. Window management and physical input belong to the host app.

## Build and test

From this directory, run `swift build --target SHCore` to build the simulation library alone. Use `swift build` for both libraries and `swift test` for both test suites.

## Use from SHR

Add the local dependency to the host package and select the products needed by each target.

```swift
.package(path: "Packages/SHEngine")
```

```swift
.target(name: "Game", dependencies: [
    .product(name: "SHCore", package: "SHEngine"),
    .product(name: "SHRendering", package: "SHEngine")
])
```

Advance one simulation clock per world. Pass the delta returned by `advance(_:)` to `steps(for:)` once per simulated frame, then update all actors and the camera together for each step. When the host pauses, use `UpdateGate` to drop the time that passed in between. Use `fraction` to interpolate the last two states for presentation. During scripted playback, advance the timeline with the frame delta and skip fixed steps for paused systems.

## Character rendering

`CharacterMesh` draws one posed mesh per character. Its center is in render coordinates. Games configure Atomic light shadows on the scene independently.
