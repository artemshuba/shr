# SH Engine

A local Swift 6.4 package for macOS 27. It exposes three libraries that games can consume separately.

- **SHCore** provides the simulation clock, the update gate for pausing, animation playback and blending, timeline, camera poses and views, control axes, controller snapshots, actions held on several devices, static collision queries and the character skin format. It has no target dependencies.
- **SHInput** uses SHCore and Apple's GameController framework to follow the controller in use.
- **SHRendering** uses SHCore, AtomicBase and AtomicAnimation for scene updates, camera presentation, GPU-skinned characters and layered fog.

The manifest resolves Atomic from `../../../Atomic/main` relative to this directory. The package needs no game data. Each game owns its file formats, scripts, camera rules and visual presets. Window management, the keyboard and button bindings belong to the host app.

## Build and test

From this directory, run `swift build --target SHCore` to build the simulation library alone. Use `swift build` for all libraries and `swift test` for all test suites.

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

## Controllers

Keep one `GamepadMonitor` for the life of the app and set `onChange`. It reports the previous and the current `GamepadState`, so presses and releases are the difference between them. Buttons are named by position. Call `release()` when the app loses focus, because the system stops delivering input then. `symbolName(for:)` returns the SF Symbol printed on the controller in use.

## Character rendering

`CharacterMesh` draws one posed mesh per character. Its center is in render coordinates. Games configure Atomic light shadows on the scene independently.
