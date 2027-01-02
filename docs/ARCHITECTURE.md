# Architecture

SHR depends on [SH Engine](../Packages/SHEngine/README.md), a local Swift package in the same repository. Both packages resolve Atomic from the same workspace checkout. The app opens directly into the game when a supported image is available.

| Target | Responsibility |
| --- | --- |
| SHEngine / SHCore | World clock, playback and blending, timeline, control axes, controller state, camera interpolation and collision queries |
| SHEngine / SHInput | Follow the connected game controller through Apple's GameController framework |
| SHEngine / SHRendering | Atomic runtime, camera submission, character meshes, layered materials and fog |
| SH1 / SH1Assets | Read PAL sectors and decode models, animation banks, textures, maps, camera zones and obstacles |
| SH1 / SH1Game | Harry, scene events, MAP0 camera rules and selection of walkable surfaces |
| SH1 / SH1Rendering | Build Atomic scenes from SH1 assets, apply PS1 shading, snow, [street material assignments](../Mods/HDTextures/MATERIALS.md) and optional café details |
| Mods | Optional additions that the base game does not know about, and the list of enabled ones |
| SH1TestSupport | The disc and GPU gates that the test targets share |
| SHR | Window, menus, disc selection, physical input, subtitle presentation, audio playback, FPS and PNG export |

The SH Engine targets have no dependencies on SH1. SHCore, SH1Assets and SH1Game run without Atomic or a window. Keep platform UI in SHR. Keep disc offsets, authored timings, location rules and original visual presets under SH1.

Each location loads a new World off the main thread. Session owns a single stage. World advances the simulation clock once per display update and steps the player and camera together. LocationSession presents their interpolated poses through the SH1 stage. Before the first map, and after Harry's death, Session has a [TitleSession](../Sources/SHR/Title/TitleSession.swift) instead. It runs the [FrontEnd](../Sources/SH1/SH1Game/Title/FrontEnd.swift): logos, movies, main menu and saves. What a page needs from the host leaves it as an outcome, such as a new game or a save to load.

## Maps

The opening, the café and the boiler room of Combat Test have code of their own. Every other map runs on its tables:

- `Location.all` is every map on the disc with content.
- `Library.map(_:loadStory:after:)` reads its geometry and its [MapStory](../Sources/SH1/SH1Assets/MapStory.swift). `MapCode` recognises what the functions of the overlay do.
- [MapProgram](../Sources/SH1/SH1Assets/MapCode/MapProgram.swift) runs the scenes of a map from the disc. SHR answers their calls of the main program.
- [World+Map](../Sources/SH1/SH1Game/World+Map.swift) plays the rows. [StorySave](../Sources/SH1/SH1Game/StorySave.swift) is what Harry carries to the next map.
- [MapGaps](../Sources/SH1/SH1Game/MapGaps.swift) names everything in a map that SHR has no answer for. [MapGapsTests](../Tests/SH1GameTests/MapGapsTests.swift) checks that nothing is left.

To port a scene, answer the calls that `MapGaps` names. Then compare the scene with the original.

## Street renderer

Enhanced lighting works in every location, and Layered fog in every one with fog. Each effect asks only for what it needs itself. Nothing asks whether a location is a street. The clouds of Layered fog show while the light of the moment has fog. In a room by day, Enhanced lighting has a thinner distance fog than the original, `MapEnvironment.roomFogDensity`, without the clouds of Layered fog or the sky: `World.isIndoors` tells a room from the streets by the area of the map, or by the snow and rain that stay out. [WindowView](../Sources/SH1/SH1Game/WindowView.swift) finds the street behind the windows of the bus and the store, which keeps the shader and fog of the original. Where the original lights a room by day from one side, `OpeningLight.sideLight` gives Enhanced a directional light without shadows. All locations share the fog shader of the original. [MapClimate](../Sources/SH1/SH1Assets/MapClimate.swift) reads the light and the weather from the header, and World lets it snow where the header names heavy snow. `Location.snowWall` keeps the flakes out of the café.

[Stage](../Sources/SH1/SH1Rendering/Stage.swift) switches the street and actors together. Original and Dynamic use the SH1 display-space fog ramp. Enhanced selects standard Atomic materials through `ShaderMaterial.baked` and enables engine distance fog. Both lit modes share the scene lights. [FlatNormals](../Sources/SH1/SH1Rendering/FlatNormals.swift) keeps the normals of the map within 37° of their faces in both lit modes, because the disc smooths the ends of a bench so far that a lamp in front of it would leave them black. [FlashlightLook](../Sources/SH1/SH1Rendering/FlashlightLook.swift) says how they divide Harry's flashlight: a narrow beam in the streets, and a wide soft light to the front under a roof, where `OpeningLight` leaves the rest nearly black. `World.isIndoors` tells the two apart. A map of the streets can have rooms too, such as the mall, and there it goes by the rooms where the original lets no snow or rain in. The hall under the mall takes the night light with Harry’s flashlight, and the boiler room takes [PitLights](../Sources/SH1/SH1Rendering/PitLights.swift) instead of the sky. Neither has a Dynamic mode. In Enhanced their walls and floors use [PitSurface](../Sources/SH1/SH1Rendering/PitSurface.swift), a lean shader with the same result. [LitSurface](../Sources/SH1/SH1Rendering/LitSurface.swift) gives the same light to the looks that a mod draws inside the street's shader, such as HD Textures. In a dark room Enhanced draws the map with [LampRoom](../Sources/SH1/SH1Rendering/LampRoom.swift). It adds the light that the original flashlight leaves on faces turned away from it, which would otherwise be black. [Street materials](../Mods/HDTextures/MATERIALS.md) describes the optional maps and offline bake.

[CutoutMap](../Sources/SH1/SH1Rendering/CutoutMap.swift) keeps the few street triangles whose picture has holes in draws of their own. The GPU skips hidden surfaces before it lights them only where nothing in front has a hole, which takes about a quarter off the GPU time of Enhanced.

The modules that run in every frame, SHCore, SHRendering, SH1Game, SH1Rendering and Mods, are optimised in debug builds too. Without that, snow and wind alone take longer than a frame at 120 Hz allows. To step through one of them in the debugger, remove `everyFrame` from its target in `Package.swift`.

## Settings

The options screen of the game shows and drives every setting. The app only describes its pages as data: a [HostPage](../Sources/SHR/Settings/HostPage.swift) has a title and a list of [HostSettings](../Sources/SHR/Settings/HostSetting.swift), each a switch, a choice of words, an action or a link to another page. [Session+Settings](../Sources/SHR/Settings/Session+Settings.swift) lists the pages. [OptionsScreen](../Sources/SH1/SH1Game/Options/OptionsScreen.swift) receives them as [SettingsPages](../Sources/SH1/SH1Game/Options/SettingsPage.swift), moves through them as through the pages of the original, and answers a change with a [SettingsRequest](../Sources/SH1/SH1Game/Options/SettingsRequest.swift). So a new setting needs one entry in Session+Settings and nothing in the screen. [Session+Developer](../Sources/SHR/Settings/Session+Developer.swift) adds the pages for those who work on the game, which only `--developer` shows. The menu bar of the system has no settings and no commands of the game. The options of the original are in [GameOptions](../Sources/SH1/SH1Game/Options/GameOptions.swift).

[QuickMenu](../Sources/SH1/SH1Game/Options/QuickMenu.swift) shows the same settings in one list over the game, with a search and the last ones on top. [Session+QuickMenu](../Sources/SHR/QuickMenu/Session+QuickMenu.swift) makes its sections from the pages, so a new setting appears there by itself, and adds those options of the original that have a few values. [KeyMonitor](../Sources/SHR/Input/KeyMonitor.swift) and Session ask it first about every key and button. While it is open the game is suspended, and [QuickMenuPainter](../Sources/SH1/SH1Rendering/Options/QuickMenuPainter.swift) draws it in the font of the disc.

## Mods

A mod is ordinary Swift in `Mods`, compiled into the game. [EnabledMods](../Mods/EnabledMods.swift) lists the ones in the build. The app passes the lists for the locations to Stage and applies the one for the loading screen itself. No other code names a mod. Without mods the menu, the shaders and the picture are those of the base game.

A [StreetMod](../Sources/SH1/SH1Rendering/StreetMod.swift) adds to the locations. Its `locations` say where: `.everywhere`, which is the default, or `.only` with a list of maps. The mods that belong to the ordinary streets share the list [foggyTown](../Mods/ModLocations+Town.swift). A mod must cope with every map that it names. It becomes a switch on the Mods page and in the quick menu, which the Enhanced preset turns on. While the switch is selected, both show the `summary` of the mod in two short lines, and why the switch is gray if it is. The choice of the player is saved by the `id`. That is the title unless the mod names another, so a mod that gets a new title keeps its first one as the `id`. It can use these extension points:

- **Objects.** `addition(to:)` receives the map, its disc and the render origin as a [StreetScene](../Sources/SH1/SH1Rendering/StreetScene.swift) and returns a node. Materials from `StreetScene.material(_:image:)` follow the lighting and fog of the street.
- **A layer over the surfaces.** `surfaceLayer()` returns a Metal function that changes the color of the road, curbs and walls inside their own shader. [SurfaceLayer](../Sources/SH1/SH1Rendering/SurfaceLayer.swift) describes the function, its texture and its two vectors. An Atomic shader material has four texture slots and the look of a surface can use three, so only one enabled mod can have a layer. A second one is refused at the start. Surfaces with a standard Atomic material, such as Physical asphalt or any surface in its original look under Enhanced lighting, show no layer.
- **Other looks for a surface.** `surfaces(of:pictures:)` returns a [StreetSurface](../Sources/SH1/SH1Rendering/StreetSurface.swift) for each palette of the street that the mod can draw differently. Several can share a palette, and the first whose `covers(_:atlas:)` accepts a triangle draws it. `coordinates(_:atlas:)` can lay the triangle out anew on a sheet. The switch of the mod shows the `presetLook` of all its surfaces. For one with several looks, Graphics Details has a picker with Original and these looks, and choosing one turns the mod on. Original is always the texture of the disc. A [SurfaceLook](../Sources/SH1/SH1Rendering/SurfaceLook.swift) is either drawn inside the street's shader by the function from `surfaceDetail()`, under the lights of each mode, or by a standard Atomic material that only Enhanced lighting shows. Only one enabled mod can have such a function. A mod without a switch sets `hasSwitch` to false.
- **A sky.** A [StreetSky](../Sources/SH1/SH1Rendering/StreetSky.swift) replaces the ambient light, background, fog and sun strength of Enhanced lighting, and can put a node in front of the camera. When the alley grows dark or Combat Test shows its night, the game dims these itself and hands the sky a [StreetDimming](../Sources/SH1/SH1Rendering/StreetDimming.swift) for its own materials. The other lighting modes ignore it. With several, the mod listed first wins. A mod that does nothing outside Enhanced sets `needsEnhancedLighting`, and the menu disables its option there.
- **Every frame.** An addition with an `update` receives a [StreetFrame](../Sources/SH1/SH1Rendering/StreetFrame.swift) before each frame while its option is on: the camera, the game's clock, the wind, where Harry and the living enemies stand, the bullets that hit no enemy as [StrayShots](../Sources/SH1/SH1Game/StrayShots.swift), and the shots and exhaust of the weapons as [Discharges](../Sources/SH1/SH1Game/Discharges.swift) with the current flash. [AirLight](../Sources/SH1/SH1Rendering/AirLight.swift) tells how bright the daylight, the lamps and the flashlight make something in the air at a point, in every lighting mode. It only draws, and cannot change the simulation. A mod that sets `needsCombat` is offered only where Harry can fight.
- **The game's gunfire.** An addition with `replacesGunfire` makes the game leave out its own muzzle flash and weapon smoke while the option is on. Blood and the light of the flash stay.
- **The game's spray of blood.** An addition with `replacesSpray` makes the game leave out the sprites that spread from a hit while the option is on. The stains and pools on the ground stay. `StreetFrame.wounds` tells the update where the latest hits were, whose blood it is and which bullet made them.
- **Harry's clips.** An addition with a `playerStyle` closure returns a [PoseStyle](../Sources/SH1/SH1Assets/PoseStyle.swift) for his model. It can replace the joints of a sample and correct the finished skeleton, and it learns how far a hop or a fall has him over the floor. Only the picture follows it, with or without a weapon. The simulation reads the keys of the disc. With several, the mod listed first wins. [GroundedFeet](../Mods/GroundedFeet/GroundedFeet.swift) is an example. `PlayerLocomotion.Motion` lists the clips he moves with.
- **Wind.** An addition with a `wind` closure returns for each frame how fast the air moves at a point. Stage asks for it before the updates and passes it to all of them in `StreetFrame.wind`, so mods that move things do not need to know which mod blows. With several, the mod listed first wins. Without one the value is `nil`. LocationSession also hands the wind of the last frame to `World.wind`, which carries the snow.
- **Shaders.** `registerShaders(on:)` registers the shaders of the mod's own materials, once. `StreetScene.shaderSource(_:)` puts the fog functions of the street before a shader, and `StreetScene.material(shader:)` makes a material that takes that fog. A live frame draws a white surface until a shader is compiled, so pass the shaders of effects that appear later to `ShaderWarmup.add(_:to:)`.
- **Pictures from the disc.** `Library.picture(_:palette:origin:size:)` reads a part of a TIM.

Stage builds an addition when its option is first turned on and drops it with the location. One with an `update` is built anew each time its option is turned on, unless it sets `startsAnew` to false.

A [RoomMod](../Sources/SH1/SH1Rendering/RoomMod.swift) adds to one interior: light placed by hand, snow through open windows or finer patterns on the surfaces. Without such light, Enhanced shows the room in the light of the streets. [CafeLight](../Mods/CafeLight/CafeLight.swift) is an example. Positions are metres on the disc's map. `lighting(of:)` returns a [RoomLighting](../Sources/SH1/SH1Rendering/RoomLighting.swift):

- **Panels.** Rectangles that shine to one side: windows and lamps. [RoomProbes](../Sources/SH1/SH1Rendering/RoomProbes.swift) follows their light through the triangles of the room when Enhanced is first chosen, with three bounces, and keeps the amount and the main direction on a grid of 25 cm. That takes about 0.15 seconds for the café on an M4 Pro. Every surface and character reads the grid, so a frame costs the same with any number of panels.
- **Volume, bounce and rest.** The inside of the room, the share of the light that its surfaces throw back, and what is left where no light arrives.
- **Sky.** One slanting light with shadows. It throws the shapes of the windows on the floor.
- **Walls.** Boxes that only throw shadows. The walls of a map have no thickness and are missing behind furniture, so that the light of the sky would leak in.
- **Haze.** The air inside. The textures in `outside` keep the light and fog of the street.
- **Unpainting.** How far the light and shadows in the textures are evened out, so that they do not double.
- **Finishes.** The palettes whose surfaces shine more than a matte one.

[LitRoom](../Sources/SH1/SH1Rendering/LitRoom.swift) draws the room and the characters with it. [RoomShade](../Sources/SH1/SH1Rendering/RoomShade.swift) gives up to four people a soft shadow away from the windows. Muzzle flashes and the lighter work as on the streets. `draft(in:)` can add a [RoomDraft](../Sources/SH1/SH1Rendering/RoomDraft.swift), snow through open windows. It names the mod whose switch it follows, and falls only with the light of the room. [Wind](../Mods/Wind/Wind.swift) adds the one of the café.

`detail(of:pictures:)` returns a [RoomDetail](../Sources/SH1/SH1Rendering/RoomDetail.swift): for each palette a picture that multiplies the texture of the disc or replaces its color. It works in every lighting mode, names the mod whose switch it follows and is off at first. [HDTextures](../Mods/HDTextures/HDTextures.swift) is an example. A type can be a StreetMod and a RoomMod at once, and has one switch then.

A [LoadingMod](../Sources/SH1/SH1Rendering/LoadingMod.swift) changes the loading screen. It receives a [RunStyle](../Sources/SH1/SH1Rendering/Menu/RunStyle.swift) with the look of the original, after the mods listed before it. Session asks the mods that are on when a new game or a saved one starts to load. [CleanLoadingScreen](../Mods/CleanLoadingScreen/CleanLoadingScreen.swift) is an example.

Pictures of a mod stay out of this repository. The player installs them as a pack in `~/Library/Application Support/SHR/Mods`, and [TexturePack](../Mods/TexturePack.swift) finds it by its `mod.json` when SHR starts. **Install Texture Pack** on the Mods page hands a zip or a folder to [TexturePackInstaller](../Mods/TexturePackInstaller.swift), which checks the pack before it replaces the old one. Session then gives Stage the new folders and builds the location anew around the same World. The app hands its folders for the streets and the rooms to Stage as [PictureFolders](../Sources/SH1/SH1Rendering/PictureFolders.swift), and Stage hands them to the mods. The base game knows none of these paths. A mod with `needsPictures` stays gray in the menu without a pack that this version of SHR can read. See [HD Textures](../Mods/HDTextures/README.md) for the layout of the pack. A mod describes its pictures when a location loads, and hands them over as [DeferredTextures](../Packages/SHEngine/Sources/SHRendering/DeferredTexture.swift). Stage makes them when the mod is first turned on, on all cores. So a mod that stays off reads no more than the headers.

To add a mod, create its folder in `Mods`, add its type to EnabledMods and declare its resources in [Package.swift](../Package.swift). Put its tests in `Tests/ModsTests`.

## Sound

One [SoundChip](../Sources/SH1/SH1Game/Music/SoundChip.swift) makes every sound of a location except the voices and the movie. [VoiceAudio](../Sources/SHR/Audio/VoiceAudio.swift) plays the voices of the scenes and of the fight, one at a time. [VoiceStream](../Sources/SH1/SH1Game/VoiceStream.swift) decides when each one begins, fades and ends, as the driver of the original does. [ChipAudio](../Sources/SHR/Audio/ChipAudio.swift) collects the commands of an update, and `LocationSession.render` hands them over with the camera of the picture.

[ChipPlayer](../Sources/SHR/Audio/ChipPlayer.swift) stands between the game and the audio thread. The audio thread never waits: it takes the commands that are due at the start of a block, or leaves them for the next one if the game is writing.

A [ChipOutput](../Sources/SHR/Audio/ChipOutput.swift) carries the result to the device. The chip keeps its state when the player switches between the two:

- [StereoOutput](../Sources/SHR/Audio/StereoOutput.swift), Original, plays what the PlayStation would.
- [PlacedOutput](../Sources/SHR/Audio/PlacedOutput.swift), Enhanced, uses Atomic's optional `AtomicSound`. A `CombatMix` with a `source` takes one of 32 [SoundSlots](../Sources/SH1/SH1Game/Music/SoundSlots.swift), and the chip hands over its samples on their own. The rest and the reverb stay in stereo. A sound without a free slot plays as in Original.

The system moves a source a little after it was told to, and a sound that starts sooner is heard from the slot's last place first. So all commands wait 40 ms in Enhanced, in their order, which also keeps the rhythm of the steps. The value was measured with built-in speakers only.

When the next map has the same song, its player takes over the chip, after the commands that still wait. The slots stay behind: an effect that is fading then goes to the sides.

A sound that starts once stays where it started. A loop moves with its updates. The attenuation of the original is already in the mix, so the sources of Atomic have none.

## Input

The keyboard monitor and [GamepadMonitor](../Packages/SHEngine/Sources/SHInput/GamepadMonitor.swift) both produce a [PlayerAction](../Sources/SH1/SH1Game/PlayerAction.swift). [KeyBindings](../Sources/SHR/Input/KeyBindings.swift) maps keys and [PadLayout](../Sources/SH1/SH1Game/PadLayout.swift) maps buttons in an original and a modern layout. To add an action, add its case and bind it for the keyboard and in both layouts. A button can list several actions, and the first one accepted at that moment runs. Session stores the chosen layout in the user defaults. Session passes them to LocationSession, which merges the devices with `HeldInputs`.

The pause is a page of [GameMenu](../Sources/SH1/SH1Game/Menu/GameMenu.swift) like the inventory or the paper map. [PauseScreen](../Sources/SH1/SH1Game/Menu/PauseScreen.swift) decides what it shows and which buttons it takes, and [PauseView](../Sources/SHR/Location/PauseView.swift) draws it. Another page can take its place without a change in the world: only `World.pause()` names it.

Presses are events. Movement, run and aim on a controller are also read as levels on every update, so a held direction survives a cutscene or a pause. [PlayerStick](../Sources/SH1/SH1Game/PlayerStick.swift) converts the left stick to the original raw range. It reaches the player beside the digital controls, because its tilt changes speed.

[ControlAssist](../Sources/SH1/SH1Game/ControlAssist.swift) carries what the modern layout changes in the rules themselves, and the original code paths run without it. [TargetFocus](../Sources/SH1/SH1Game/TargetFocus.swift) picks the enemy. WeaponController then takes that lock in its usual phases, with the original raise, switch and shot timing.

Camera-relative movement is a layer above the original controls. [CameraSteering](../Sources/SH1/SH1Game/CameraSteering.swift) turns the direction on screen into a heading. World then rotates Harry toward it and passes plain forward movement to the same player code, so speeds, strides and wall reactions do not change. With `ControlAssist.steersFreely`, [CameraTrail](../Sources/SH1/SH1Game/CameraTrail.swift) gives RoadCamera a facing that follows Harry slowly, and [IntentBridge](../Sources/SH1/SH1Game/IntentBridge.swift) carries a direction over the center of the stick. [Retreat](../Sources/SH1/SH1Game/Retreat.swift) turns a direction toward the camera into backing up. Cutscenes always see the real facing.

## Combat

[CombatScene](../Sources/SH1/SH1Game/CombatScene.swift) runs one encounter. It owns the update order and Harry's full-body actions: finishing moves, injuries and the struggle in an enemy's hold. The rest belongs to three types:

- [WeaponController](../Sources/SH1/SH1Game/WeaponController.swift) is Harry's armed upper body: buttons, weapon phases, animation rows, aiming and attacks. Entering a phase replaces its [WeaponAction](../Sources/SH1/SH1Game/WeaponAction.swift), so a phase never sees what the previous one latched.
- [CombatEnemyGroup](../Sources/SH1/SH1Game/CombatEnemyGroup.swift) holds the enemies in stable slots and applies their strikes to Harry in slot order.
- [CombatField](../Sources/SH1/SH1Game/CombatField.swift) is what both sides write to: random draws, effects, sounds, missed bullets and the noise that enemies hear.

The order of updates and random draws is observable in the original. Keep it when moving code between these types.

### Adding an enemy

1. Conform the actor to [CombatEnemy](../Sources/SH1/SH1Game/CombatEnemy.swift) in its own `Name+CombatEnemy.swift`. The conformance covers damage, the update, sounds and the figure that the stage draws.
2. Add a preset to [CombatOpponents](../Sources/SH1/SH1Game/CombatOpponents.swift). The menu reads its name from it.
3. Place the preset in [EncounterSpawner](../Sources/SH1/SH1Game/EncounterSpawner.swift).

The scene, the weapon code, the stage and the app need no changes. An enemy that holds Harry also conforms to `HoldingEnemy`.

## Tests

Tests that read original data use `@Test(.needsDisc)` and `TestDisc.library()` from [SH1TestSupport](../Tests/SH1TestSupport/TestDisc.swift). Take locations and combat assets from `TestDisc.map(_:loadStory:)` and `TestDisc.combatAssets()`. The tests of a process share them, because decoding them takes longer than most tests. The maps of the four places with tests of their own stay in memory. Of all others `TestDisc` keeps only the latest few. Tests that need an Apple GPU or create a `Stage` add `.needsMetal`. Only a few of these run at once, because every stage takes hundreds of megabytes. SwiftPM builds one test target per module. SHRTests loads the app's session and runs only with SwiftPM. The Xcode scheme compiles the others into a single bundle, so internal helper names must be unique across targets.

## Work on SHR

- `swift test` runs the tests that need no disc. With `SH_DISC="/absolute/path/to/your.bin"` it runs all of them. `swift test --package-path Packages/SHEngine` tests the shared engine package.
- Check the format with `swift format lint --strict -r -p Sources Tests Mods`.
- Never commit disc images or anything taken from them. Git ignores `LocalDiscs/`, where you can keep yours. SHR looks for it there.
- After adding or removing files of the app or changing [project.json](../project.json), run `xcodegen generate --spec project.json`. XcodeGen 2.49.1 is known to work.
- [Package.swift](../Package.swift), the one of [SHEngine](../Packages/SHEngine/Package.swift) and `project.json` name the same revision of Atomic. Set `ATOMIC_PATH` to an absolute path to build with a local checkout: `ATOMIC_PATH="$HOME/Atomic" swift build`.
- To release a version, set it in [build-app.sh](../build-app.sh) and `project.json`, regenerate the project and push a tag with the same number, such as `0.2`. The [release workflow](../.github/workflows/release.yml) builds the app and puts it on a draft release, which you publish by hand.
