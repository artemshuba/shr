import SHCore
import SH1Assets
import Foundation
import simd

/// A loaded location, independent of the window and render loop.
package struct World: Sendable {
    package let map: MapScene
    package private(set) var camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    package private(set) var controlling: Bool
    private enum ActiveScript: Sendable {
        case opening(OpeningScene)
        case footsteps(FootstepsScene)
        case movie(ticks: Int)
        case spotted(CherylScene)
        case pursuit(PursuitScene)
        case message(MessageScene)
        case lighter(LighterScene)
        case lockedDoor(LockedDoorScene)
        case room(RoomChange)
    }

    private static let hz = 120
    /// The gap where Cheryl disappears. func_800DC8D8.
    private static let alleySource = SIMD3<Float>(-57, 1, -47)
    /// Metres above the ground for the rattle of a locked door. func_800D9610.
    private static let doorSoundHeight: Float = 1.2
    /// Entry 1356 of the sound table has no trim.
    private static let lighterTrim = 0
    private var script: ActiveScript?
    private var pursuit = CherylPursuit()
    private var confirmPrompt = false
    /// Cheryl vanishing at the end of the alley.
    package private(set) var alleyCue: CombatMix?
    package private(set) var doorCue: DoorCue?
    /// Harry striking the lighter.
    package private(set) var lighterCue: CombatMix?
    private var storyMusic: StoryMusic?
    /// The volumes of ``MapScene/music``. Nil while the map has not started it.
    package var musicMix: MusicMix? { storyMusic?.mix }
    private(set) var events = EventDispatcher([])
    var activeEvent: MapEvent? { events.current }
    package var opening: OpeningScene? {
        if case let .opening(scene) = script { return scene }
        return nil
    }
    /// Callbacks that wait for their scenes. The rows stay out of the scan, so that the doors around them still work.
    private static let missingScenes: Set<MapEvent.Callback> = [.nightmare]
    /// How far the light of the street has given way to the dark one, from 0 to 1.
    package var darknessWeight: Float { darkness.weight }
    package var spottedCheryl: Bool { events.flags.contains(4) }
    package var movieFrame: Int? {
        guard case let .movie(ticks) = script else { return nil }
        return ticks * OpeningMedia.fps / Self.hz
    }
    package private(set) var voiceCue: Int?
    /// The picture of this tick. The player's look only turns the camera of a road.
    private var eye: CameraPose {
        roadCamera.isDirected
            ? roadCamera.pose : manualLook.apply(to: roadCamera.pose, player: player, collision: collision)
    }
    private var lens = EventLens()
    private var combatClock = CombatClock()
    private var eventClock = EventClock(hz: World.hz)
    private var skipRequested = false
    private var black = 0
    private var revealing = false
    package var blackOpacity: Double { Double(black) / 4095 }
    package private(set) var openingAmbience = false
    private var darkness = Darkness()
    package private(set) var darknessCue: Darkness.Cue?
    package private(set) var weather = StreetWeather()
    /// The looping rain, which sounds from where Harry stands.
    package private(set) var rainMix: CombatMix?
    private var rain = RainField()
    /// `nil` where it never snows.
    private var snow: SnowField?
    package private(set) var lighter = Lighter()
    package private(set) var wheelchair = Wheelchair()
    package private(set) var insects = AlleyInsects()
    /// The loop of the wheel, while Harry is close to it.
    package var wheelMix: CombatMix? { wheelchair.mix(player: player.position, camera: camera) }
    package private(set) var cheryl: OpeningCheryl?
    package var borderOpacity: Double { opening != nil ? 1 : lens.shade }
    /// Text moves up while the black bars of a scene cover the lower edge.
    package var isFramed: Bool { opening != nil || lens.isFramed }

    package func fieldOfView(gameplay: Float) -> Float {
        opening?.fov ?? lens.fov(gameplay: gameplay)
    }

    package var inCutscene: Bool { activeEvent != nil }
    package var subtitle: String? {
        switch script {
        case let .opening(scene): scene.subtitle
        case let .footsteps(scene): scene.subtitle
        case let .spotted(scene): scene.subtitle
        case let .pursuit(scene): scene.subtitle
        case let .message(scene): scene.subtitle
        case let .lighter(scene): scene.subtitle
        case .movie, .lockedDoor, .room, nil: nil
        }
    }
    private var feet = PlayerFootsteps()
    private var random = CombatRandom()
    /// Footsteps since the last display update, in simulation order.
    package private(set) var footsteps: [StoryFootstep] = []
    private var clock = SimulationClock(hz: World.hz)
    package var sceneTime: Double { clock.elapsed }
    package var visiblePlayer: TownPlayer? {
        guard controlling else { return nil }
        return opening?.actor(player) ?? player
    }
    package var raindrops: [RainDrop] {
        weather.drops > 0 ? rain.drops(at: weather.pictureFraction) : []
    }
    package var snowflakes: [SnowFlake] { snow?.flakes ?? [] }
    package var defaultFOV: Float {
        guard controlling else { return 66 }
        return PALCamera.fov()
    }

    private let collision: TownCollision
    private var player: TownPlayer
    private var roadCamera: RoadCamera
    private var manualLook = CameraLook(style: .limited)
    package var lookStyle: LookStyle {
        get { manualLook.style }
        set { if newValue != manualLook.style { manualLook = CameraLook(style: newValue) } }
    }
    /// Tilt of -1...1 with +Y up for the limited look. It lasts until changed.
    package var glance = SIMD2<Float>.zero
    private var steering = CameraSteering()
    private var bridge = IntentBridge()
    private var retreat = Retreat()
    private var trail = CameraTrail()
    package var movement = MovementStyle.original
    package var assist = ControlAssist()
    private var previousStep: (player: TownPlayer, camera: CameraPose)?

    /// Present Harry and the camera on the same clock, one simulation tick
    /// behind wall time. Live mouse input still applies immediately.
    package var presentation: (player: TownPlayer?, camera: CameraPose) {
        guard controlling, opening == nil, let old = previousStep else {
            return (visiblePlayer, camera)
        }
        let t = clock.fraction
        let actor = player.interpolated(from: old.player, fraction: t, step: clock.step)
        let view = old.camera.interpolated(to: roadCamera.pose, fraction: t)
        guard !roadCamera.isDirected else { return (actor, view) }

        return (actor, manualLook.apply(to: view, player: actor, collision: collision, fraction: t))
    }

    // Keep the entire encounter out of story worlds and off small
    // worker stacks. A single-element buffer gives snapshots native
    // copy-on-write semantics, including nested scene mutations.
    private struct Encounter: Sendable {
        private var storage: ContiguousArray<CombatScene>

        init(_ value: CombatScene) { storage = [value] }

        var scene: CombatScene {
            _read { yield storage[0] }
            _modify { yield &storage[0] }
        }
    }

    private var encounter: Encounter?
    package let combatAssets: CombatAssets?
    package var combat: CombatScene? { encounter?.scene }

    package mutating func combatKey(_ key: CombatKey, down: Bool) {
        if controlling { encounter?.scene.key(key, down: down) }
    }

    /// Asks a modern lock for the next enemy on that side of the screen, 1 for the right.
    package mutating func switchTarget(toward side: Int) {
        // Facing the camera, Harry has the screen's right on his left.
        let facesCamera = cos(player.yaw - roadCamera.pose.heading) < 0
        encounter?.scene.switchTarget(to: facesCamera ? -side : side)
    }

    package mutating func cycleWeapon(by step: Int) {
        if controlling { encounter?.scene.cycleWeapon(by: step) }
    }

    package mutating func setUnlimitedAmmunition(_ enabled: Bool) {
        encounter?.scene.arms.ammunition.unlimited = enabled
    }

    package mutating func toggleFlashlight() {
        if controlling { encounter?.scene.toggleFlashlight() }
    }

    package mutating func stopCombatInput() { encounter?.scene.stop() }

    package init(map: MapScene, combatAssets: CombatAssets? = nil) {
        self.combatAssets = combatAssets
        self.map = map
        roadCamera = RoadCamera(zones: map.cameraZones)
        collision = TownCollision(map: map)
        player = TownPlayer(collision: collision, opening: map.opening)
        controlling = true
        restart()
    }

    private mutating func restart(rules: CombatRules? = nil) {
        previousStep = nil
        lens = EventLens()
        clock = SimulationClock(hz: World.hz)
        combatClock = CombatClock()
        eventClock = EventClock(hz: World.hz)
        skipRequested = false
        confirmPrompt = false
        alleyCue = nil
        doorCue = nil
        lighterCue = nil
        darkness = Darkness()
        darknessCue = nil
        weather = StreetWeather()
        rainMix = nil
        rain = RainField()
        snow = map.location == .opening ? SnowField() : nil
        lighter = Lighter()
        wheelchair = Wheelchair()
        insects = AlleyInsects()
        pursuit = CherylPursuit()
        let unlimited = encounter?.scene.arms.ammunition.unlimited ?? true
        var settings = rules ?? encounter?.scene.arms.rules ?? CombatRules()
        settings.aim.dark = false
        encounter = combatAssets.map {
            Encounter(CombatScene(collision: collision, rig: CombatRig($0), rules: settings, player: player))
        }
        encounter?.scene.arms.ammunition.unlimited = unlimited
        openingAmbience = encounter != nil
        storyMusic = map.music != nil && encounter == nil ? StoryMusic() : nil
        voiceCue = nil
        feet = PlayerFootsteps()
        cheryl = nil
        revealing = false
        black = map.opening == nil || encounter != nil ? 0 : 4095
        let rows = encounter == nil ? map.opening?.events ?? [] : []
        events = EventDispatcher(rows.filter { $0.callback.map(Self.missingScenes.contains) != true })
        script = nil
        confirmPrompt = false
        footsteps = []
        // Prime the first image without committing the callback's entry flag.
        _ = events.beginTick(at: player.groundPosition, yaw: player.yaw)
        prepareSelection()
        if let opening { camera = opening.camera } else { startFollowing() }
    }

    private mutating func prepareSelection() {
        guard case let .selected(row) = events.state, let track = map.opening else { return }
        switch row.target {
        case .callback(.wake):
            script = .opening(OpeningScene(track))
        case .callback(.spotted):
            let shot = CherylScene(track: track, cheryl: cheryl ?? OpeningCheryl(collision: collision))
            script = .spotted(shot)
            // Its first picture follows the movie at once.
            shot.command.map { roadCamera.apply($0) }
            roadCamera.update(CameraSubject(player), seconds: 0, lens: lens)
            previousStep = nil
            camera = roadCamera.pose
        case .callback(.redirectSouth), .callback(.redirectEast), .callback(.redirectWest),
            .callback(.redirectDiagonal), .callback(.alley), .callback(.sideAlley):
            if let callback = row.callback {
                script = .pursuit(PursuitScene(callback, prompt: track.redirectText))
            }
        case .callback(.deadEnd):
            script = .message(MessageScene(track.pages(from: OpeningTrack.deadEndMessage), stopsFirst: true))
            return
        case .callback(.darkness):
            script = .lighter(LighterScene(track))
        case .callback(.lockedDoor):
            script = .lockedDoor(LockedDoorScene())
            return
        case let .callback(callback):
            guard let scene = FootstepsScene(callback: callback, track: track, player: player) else {
                events.suspendSelection()
                return
            }
            script = .footsteps(scene)
        case .movie(16) where map.media != nil:
            script = .movie(ticks: 0)
        case .room(let entry):
            script = .room(RoomChange(entry))
            return
        case .message(let id):
            script = .message(MessageScene(track.pages(from: id)))
            return
        case .movie, .setFlag, .map:
            events.suspendSelection()
            return
        }
        manualLook = CameraLook(style: manualLook.style)
    }

    package mutating func interact() {
        guard controlling else { return }
        if awaitsConfirmation {
            confirmPrompt = true
        } else {
            events.requestAction()
        }
    }

    private var awaitsConfirmation: Bool {
        switch script {
        case .pursuit(let scene): scene.subtitle != nil
        case .message(let scene): scene.subtitle != nil
        case .lighter(let scene): scene.subtitle != nil
        default: false
        }
    }

    private mutating func completeEvent() {
        script = nil
        confirmPrompt = false
        events.returnToGameplay(at: player.groundPosition, yaw: player.yaw)
        prepareSelection()
    }

    package mutating func skipCutscene() {
        if opening != nil {
            skipRequested = true
            return
        }
        switch script {
        case .message, .lighter:
            confirmPrompt = awaitsConfirmation
            return
        default: break
        }

        if movieFrame != nil {
            // The movie player returns to the queued callback on skip.
            _ = events.beginTick(at: player.groundPosition, yaw: player.yaw)
            completeEvent()
            return
        }
        finishForExploration()
    }

    /// The debug camera can leave even while OPEN is loading.
    mutating func finishForExploration() {
        guard inCutscene else { return }
        skipRequested = false
        black = 0
        if opening != nil { cheryl = OpeningCheryl(collision: collision) }
        voiceCue = nil
        // Host shortcut. Commit each selected row in order and run the
        // remaining waypoint logic silently to preserve the normal exit pose.
        while let active = script {
            _ = events.beginTick(at: player.groundPosition, yaw: player.yaw)
            switch active {
            case .opening, .movie, .message, .lockedDoor: break
            case .room(let change):
                enter(change.entry)
                continue
            case .pursuit(var scene):
                var timer = EventClock(hz: Self.hz)
                var completed = false
                for _ in 0..<(Self.hz * 30) {
                    let raw = timer.tick()
                    let effective = scene.slow ? raw / 2 : raw
                    let eye = roadCamera.pose
                    let done = scene.tick(
                        raw: raw, confirm: true, player: &player, child: &cheryl,
                        events: &events, collision: collision)
                    scene.command.map { roadCamera.apply($0) }
                    updatePursuit(raw: effective, eye: eye, scripted: true)
                    roadCamera.update(CameraSubject(player), seconds: Float(effective) / 4096, lens: lens)
                    if done {
                        completed = true
                        break
                    }
                }
                // A blocked waypoint must never reselect itself indefinitely.
                guard completed else {
                    script = .pursuit(scene)
                    return
                }
            case .lighter(var scene):
                var timer = EventClock(hz: Self.hz)
                for _ in 0..<(Self.hz * 30) {
                    let raw = timer.tick()
                    let done = scene.tick(
                        raw: raw, confirm: true, isFramed: true, player: &player, lighter: &lighter, events: &events,
                        collision: collision)
                    updateDarkness(raw: raw, pace: .callback)
                    if done { break }
                }
            case let .footsteps(scene):
                scene.skip(player: &player, collision: collision)
            case .spotted(var scene):
                var timer = EventClock(hz: World.hz)
                for _ in 0..<(Self.hz * 60) {
                    if scene.tick(raw: timer.tick(), seconds: clock.step, player: &player, collision: collision) {
                        break
                    }
                }
                cheryl = scene.cheryl
                events.setFlag(4)
            }
            completeEvent()
        }

        feet = PlayerFootsteps()
        footsteps = []
        startFollowing()
    }

    package mutating func reset(combatRules: CombatRules? = nil) {
        if controlling {
            player = TownPlayer(collision: collision, opening: map.opening)
            restart(rules: combatRules)
        } else {
            camera =
                switch map.location {
                case .cafe: CameraPose(position: [3.4, 1.55, -265.9], yaw: 0.08, pitch: 0.12)
                case .opening: CameraPose(position: [-5.5, 1.65, -155.5], yaw: .pi, pitch: 0.1)
                case .town: CameraPose(position: [18.7, 1.65, -51.5], yaw: 0.42, pitch: -0.07)
                }
        }
    }

    package mutating func controlHarry(_ enabled: Bool) {
        guard enabled != controlling else { return }
        finishForExploration()
        stopCombatInput()
        events.cancelAction()
        controlling = enabled
        if enabled { startFollowing() }
    }

    /// - Parameter entrance: See ``RoadCamera/init(zones:entrance:)``.
    private mutating func startFollowing(returningFromOpening: Bool = false, entrance: CameraDoor.Sway? = nil) {
        lens = EventLens()
        if returningFromOpening { lens.returnFromOpening() }
        roadCamera = RoadCamera(zones: map.cameraZones, entrance: entrance)
        previousStep = nil
        manualLook = CameraLook(style: manualLook.style)
        steering = CameraSteering()
        bridge = IntentBridge()
        retreat = Retreat()
        trail = CameraTrail()
        let subject = encounter?.scene.cameraSubject(player, turnRate: 0, elapsed: 0) ?? CameraSubject(player)
        pursuit.command.map { roadCamera.apply($0) }
        roadCamera.update(subject, seconds: 0, lens: lens)
        camera = roadCamera.pose
    }

    package mutating func look(horizontal: Float, vertical: Float) {
        guard !inCutscene else { return }
        if controlling {
            guard !roadCamera.isDirected, manualLook.style == .free else { return }
            manualLook.drag(horizontal: horizontal, vertical: vertical)
            steering.turnView(by: -horizontal)
            camera = eye
        } else {
            camera.yaw -= horizontal
            camera.pitch = min(1.5, max(-1.5, camera.pitch + vertical))
        }
    }

    /// Game_PlayerMapPositionSet and GameBoot_NpcInit. Nobody follows Harry through the door.
    private mutating func enter(_ entry: RoomEntry) {
        script = nil
        cheryl = nil
        feet = PlayerFootsteps()
        pursuit.releaseCamera()
        player.place(at: entry.position, facing: entry.yaw, collision: collision)
        events.enterRoom()
        startFollowing(entrance: entry.hasDoorCamera ? .standard : nil)
    }

    private mutating func updatePursuit(raw: Int, eye: CameraPose, scripted: Bool) {
        pursuit.update(
            raw: raw, player: player, child: &cheryl, events: &events,
            eye: eye, projection: lens.projection, collision: collision)
        pursuit.command.map { roadCamera.apply($0) }
        if let point = pursuit.contact { stepCheryl(at: point, running: true, eye: eye, scripted: scripted) }
        if pursuit.vanished {
            alleyCue = CombatMix(storySoundAt: Self.alleySource, player: player.position, camera: eye)
        }
    }

    /// g_Player_DisableControl. A map callback moves both actors itself.
    private var isScripted: Bool {
        if case .callback = activeEvent?.target { return true }
        return false
    }

    /// WorldEnv_IsWorldLit. The new light of the lighter counts from the moment its flame appears.
    private var isLit: Bool { !darkness.isDark || lighter.flame != nil }

    private var darknessPace: Darkness.Pace {
        switch activeEvent?.target {
        case .callback: .callback
        case .message: .frozen
        default: .gameplay
        }
    }

    /// The rest of Map_WorldObjectsUpdate, after the event of the tick.
    private mutating func updateDarkness(raw: Int, pace: Darkness.Pace) {
        guard let path = map.opening?.darknessPath else { return }

        let cue = darkness.update(raw: raw, pace: pace, at: player.groundPosition, path: path, events: &events)
        if let cue { darknessCue = cue }
        if cue == .deepens { weather.startRain() }
        lighter.update(
            raw: pace == .frozen ? 0 : raw, flickers: events.flags.contains(LighterScene.litFlag), random: &random)
        let eye = eye, height = player.position.y
        weather.advance(raw: pace == .frozen ? 0 : raw) { weather in
            rain.step(weather, camera: eye) { collision.ground($0) ?? height }
        }
        rainMix = weather.rainAttenuation.map {
            CombatMix(attenuation: $0, balance: CombatMix.pan(player.position, eye))
        }
    }

    /// What moves in the alley whatever Harry does.
    private mutating func updateAlley(raw: Int) {
        guard map.opening != nil else { return }

        let raw = darknessPace == .frozen ? 0 : raw
        wheelchair.update(raw: raw, player: player.groundPosition)
        if wheelchair.hasStarted { openingAmbience = false }
        insects.update(raw: raw, player: player.groundPosition, flame: player.lighterHand)
    }

    /// A message holds the snow, as everything else.
    private mutating func updateSnow(seconds: Double) {
        guard darknessPace != .frozen else { return }

        let height = player.position.y
        snow?.advance(seconds: seconds, weather: weather, camera: camera) { collision.ground($0) ?? height }
    }

    // Main gameplay updates the road camera before player control and
    // NPCs. Both the view and this tick's spatial cues use that snapshot.
    private mutating func advanceCombat(
        raw: Int, dt: Float, controls: Set<Control>, stick: PlayerStick, running: Bool
    ) {
        let turn = (player.yaw - (previousStep?.player.yaw ?? player.yaw)).wrapped / dt
        guard let subject = encounter?.scene.cameraSubject(player, turnRate: turn, elapsed: raw) else { return }
        let oldView = roadCamera.pose
        let farView = controls.contains(.farView)
        let pace = trailPace(brisk: farView || encounter?.scene.hasTarget == true)
        let cut = roadCamera.update(
            trail.follow(subject, pace: pace, seconds: dt), seconds: dt, farView: farView, lens: lens)
        previousStep = (player, cut ? roadCamera.pose : oldView)
        let heading = heading(controls: controls, stick: stick, running: running, seconds: dt)
        let ear = manualLook.apply(to: roadCamera.pose, player: player, collision: collision)
        encounter?.scene.tick(
            combatClock.next(raw: raw), player: &player, controls: stick.steer(controls), stick: stick,
            heading: heading, running: running, collision: collision, camera: ear, assist: assist)
        recenterLook(after: subject, from: oldView, seconds: dt)
    }

    private func trailPace(brisk: Bool) -> CameraTrail.Pace {
        guard assist.steersFreely && movement == .cameraRelative else { return .immediate }

        return brisk ? .brisk : .slow
    }

    /// Where camera-relative input asks Harry to go, seen from the current shot.
    private mutating func heading(
        controls: Set<Control>, stick: PlayerStick, running: Bool, seconds dt: Float
    ) -> MoveHeading? {
        guard movement == .cameraRelative else { return nil }

        var intent = MoveIntent(controls, stick: stick)
        if assist.steersFreely && !inCutscene {
            intent = bridge.update(intent, seconds: dt)
        } else {
            bridge = IntentBridge()
        }
        let heading = steering.heading(
            for: intent, shot: roadCamera.pose.heading,
            look: roadCamera.isDirected ? 0 : manualLook.steeringYaw, seconds: dt)

        // A run turns him around, unless a ready weapon rules out running.
        let walks = !running || encounter?.scene.isWeaponReady == true
        guard assist.steersFreely && walks, let heading, let intent else {
            retreat.end()
            return heading
        }

        let step = retreat.update(
            heading, direction: intent.angle, facing: player.yaw,
            locked: encounter?.scene.isTargetLocked == true)
        steering.turnView(by: (step.yaw - heading.yaw).wrapped)
        return step
    }

    private mutating func recenterLook(after subject: CameraSubject, from oldView: CameraPose, seconds dt: Float) {
        let moving = subject.speed > 0 || subject.turnRate != 0
        switch (manualLook.style, movement) {
        case (.original, _): break
        case (.limited, _):
            manualLook.glance(inCutscene ? .zero : glance, wide: roadCamera.isLookingAhead, seconds: dt)
        case (.free, .original): manualLook.advance(seconds: dt, moving: moving)
        case (.free, .cameraRelative):
            manualLook.advance(seconds: dt, moving: moving, swing: (roadCamera.pose.heading - oldView.heading).wrapped)
        }
    }

    /// Consume a display interval. Input lock is sampled once per display,
    /// while the scene and its fade advance once per simulation tick.
    package mutating func advance(
        seconds: Double, controls: Set<Control>, stick: PlayerStick = .neutral, running: Bool
    ) {
        footsteps = []
        voiceCue = nil
        alleyCue = nil
        doorCue = nil
        lighterCue = nil
        darknessCue = nil
        encounter?.scene.clearSounds()
        guard seconds.isFinite, seconds > 0 else { return }
        let delta = clock.advance(seconds)
        let dt = Float(clock.step)
        if controlling {
            let locked = inCutscene
            for _ in 0..<clock.steps(for: delta) {
                let raw = eventClock.tick()
                defer {
                    if revealing && black > 0 { black = max(0, black - 3 * raw) }
                }
                updateAlley(raw: raw)
                if encounter != nil {
                    advanceCombat(raw: raw, dt: dt, controls: controls, stick: stick, running: running)
                    continue
                }
                advanceStory(
                    raw: raw, dt: dt, controls: controls, stick: stick, running: running, locked: locked)
            }
            if opening == nil { camera = eye }
        } else {
            moveFreeCamera(delta: delta, controls: stick.steer(controls), strength: stick.strength)
        }
        updateSnow(seconds: delta)
    }

    /// Event selection reads the previous pose. A movie or a scripted camera
    /// can own the entire tick, including the frame that releases control.
    private mutating func advanceStory(
        raw: Int, dt: Float, controls: Set<Control>, stick: PlayerStick, running: Bool, locked: Bool
    ) {
        // vwGetViewPosition still observes the last committed pose
        // when Map_WorldObjectsUpdate runs, including callback exits.
        let lastEye = spottedCheryl && !events.flags.contains(6) ? eye : roadCamera.pose
        let before = player
        let scripted =
            events.beginTick(at: player.groundPosition, yaw: player.yaw, worldLit: isLit) != nil
        assert(scripted == (script != nil))
        if !holdsFrames { storyMusic?.tick(flags: events.flags) }
        let farView = !locked && !inCutscene && lens.shade == 0 && controls.contains(.farView)
        let pace = darknessPace, moved = isScripted
        stepHarry(scripted: moved, eye: lastEye)

        var effective = raw
        var cinematic = true
        switch script {
        case .opening(let shot):
            advanceOpening(shot, raw: raw, dt: dt)
            return
        case .movie(let ticks):
            advanceMovie(ticks)
            return
        case .spotted(let scene):
            advanceSpotted(scene, raw: raw)
        case .pursuit(let scene):
            cinematic = scene.cinematic
            if scene.slow { effective /= 2 }
            advancePursuit(scene, raw: raw)
        case .footsteps(let scene):
            advanceFootsteps(scene, raw: raw)
        case .message(let scene):
            cinematic = false
            advanceMessage(scene, raw: raw)
        case .lighter(let scene):
            advanceLighter(scene, raw: raw, eye: lastEye)
        case .lockedDoor(let scene):
            cinematic = false
            advanceLockedDoor(scene, raw: raw)
        case .room(let change):
            advanceRoom(change, raw: raw)
            return
        case nil:
            if !spottedCheryl { cheryl?.advance(raw: raw) }
            movePlayer(
                dt, controls: locked ? [] : controls, stick: locked ? .neutral : stick, running: running)
            // Event_Update tested the pre-movement pose. The callback
            // sees the actor left by the rest of the selection tick.
            prepareSelection()
        }

        if spottedCheryl {
            updatePursuit(raw: effective, eye: lastEye, scripted: moved)
            updateDarkness(raw: effective, pace: pace)
        }
        lens.advance(active: scripted && cinematic, seconds: clock.step, effective: effective)
        followPlayer(from: before, scripted: scripted, farView: farView, dt: dt)
    }

    /// The original plays the movie and loads a room without running its frame loop.
    private var holdsFrames: Bool {
        switch script {
        case .movie, .room: true
        default: false
        }
    }

    private mutating func movePlayer(_ dt: Float, controls: Set<Control>, stick: PlayerStick, running: Bool) {
        guard let heading = heading(controls: controls, stick: stick, running: running, seconds: dt) else {
            player.update(
                dt, controls: stick.steer(controls), stick: stick, running: running, collision: collision)
            return
        }

        player.steer(
            toward: heading, seconds: dt,
            rate: assist.steersFreely ? TownPlayer.quickSteeringRate : TownPlayer.steeringRate)
        player.update(
            dt, controls: heading.controls(from: controls), stick: heading.legStick, running: running,
            collision: collision)
    }

    /// Reads the pose before this tick moves it, as the original player control does.
    private mutating func stepHarry(scripted: Bool, eye: CameraPose) {
        let steps = feet.advance(
            player.footing(scripted: scripted), material: collision.material(at: player.groundPosition),
            random: &random)
        for step in steps {
            footsteps.append(
                StoryFootstep(
                    .harry(step.cue), at: player.position, volume: step.gain, pitch: step.pitch,
                    player: player.position, camera: eye))
        }
    }

    /// Cheryl_ControlUpdate. Her steps fade with the distance only while Harry is free to chase her.
    private mutating func stepCheryl(at point: SIMD3<Float>, running: Bool, eye: CameraPose, scripted: Bool) {
        let pitch = PlayerFootsteps.pitches(on: collision.material(at: [point.x, point.z]), random: &random)
        let volume =
            scripted ? StoryFootstep.sceneVolume : StoryFootstep.chaseVolume(from: point, to: player.position)
        footsteps.append(
            StoryFootstep(
                .cheryl, at: point, volume: volume, pitch: running ? pitch.high : pitch.low,
                player: player.position, camera: eye))
    }

    /// Cheryl_DistantFootstepSfxPlay. Nobody is there: the sound only shows the way.
    private mutating func stepInDistance(eye: CameraPose) {
        let way = simd_normalize(FootstepsScene.source - player.groundPosition) * StoryFootstep.distantRange
        footsteps.append(
            StoryFootstep(
                .cheryl, at: [player.position.x + way.x, 0, player.position.z + way.y],
                volume: StoryFootstep.distantVolume + random.rand16(.footsteps) % 32,
                pitch: random.rand16(.footsteps) % 32 - 16, player: player.position, camera: eye))
    }

    private mutating func advanceMovie(_ ticks: Int) {
        if (ticks + 1) * OpeningMedia.fps >= (map.media?.frames.count ?? 0) * Self.hz {
            completeEvent()
        } else {
            script = .movie(ticks: ticks + 1)
        }
    }

    private mutating func advanceSpotted(_ incoming: CherylScene, raw: Int) {
        var scene = incoming
        let done = scene.tick(raw: raw, seconds: clock.step, player: &player, collision: collision)
        cheryl = scene.cheryl
        if let cue = scene.voice { voiceCue = cue }
        if scene.footstep {
            stepCheryl(
                at: scene.cheryl.position, running: scene.cheryl.isRunning, eye: roadCamera.pose, scripted: true)
        }

        if done {
            events.setFlag(4)
            completeEvent()
        } else {
            script = .spotted(scene)
        }
        scene.command.map { roadCamera.apply($0) }
    }

    private mutating func advancePursuit(_ incoming: PursuitScene, raw: Int) {
        var scene = incoming
        let done = scene.tick(
            raw: raw, confirm: confirmPrompt, player: &player,
            child: &cheryl, events: &events, collision: collision)
        confirmPrompt = false
        scene.command.map { roadCamera.apply($0) }
        if done { completeEvent() } else { script = .pursuit(scene) }
    }

    private mutating func advanceMessage(_ incoming: MessageScene, raw: Int) {
        var scene = incoming
        let done = scene.tick(raw: raw, confirm: confirmPrompt, player: &player, collision: collision)
        confirmPrompt = false
        if done { completeEvent() } else { script = .message(scene) }
    }

    private mutating func advanceLighter(_ incoming: LighterScene, raw: Int, eye: CameraPose) {
        var scene = incoming
        let done = scene.tick(
            raw: raw, confirm: confirmPrompt, isFramed: lens.shade == 1, player: &player, lighter: &lighter,
            events: &events, collision: collision)
        confirmPrompt = false
        if scene.strikes {
            lighterCue = CombatMix(
                storySoundAt: player.position, trim: Self.lighterTrim, player: player.position, camera: eye)
        }
        if done { completeEvent() } else { script = .lighter(scene) }
    }

    private mutating func advanceLockedDoor(_ incoming: LockedDoorScene, raw: Int) {
        var scene = incoming
        let done = scene.tick(raw: raw, player: &player, collision: collision)
        if scene.rattles, case let .facing(center, _, _) = activeEvent?.trigger {
            let door = SIMD3(center.x, Self.doorSoundHeight, center.y)
            doorCue = .isLocked(
                CombatMix(storySoundAt: door, player: player.position, camera: roadCamera.pose))
        }

        if done { completeEvent() } else { script = .lockedDoor(scene) }
    }

    /// Hold the last picture until the other room is ready, then fade in from black.
    private mutating func advanceRoom(_ incoming: RoomChange, raw: Int) {
        var change = incoming
        if change.isStarting {
            doorCue = .opens
            previousStep = nil
        }

        revealing = change.tick(raw: raw)
        if revealing {
            black = 4095
            enter(change.entry)
        } else {
            black = change.shade
            script = .room(change)
        }
    }

    private mutating func advanceFootsteps(_ incoming: FootstepsScene, raw: Int) {
        var scene = incoming
        cheryl?.advance(raw: raw)
        let done = scene.advance(clock.step, raw: raw, player: &player, collision: collision)
        if scene.playStep { stepInDistance(eye: camera) }
        if done { completeEvent() } else { script = .footsteps(scene) }
    }

    private mutating func advanceOpening(_ opening: OpeningScene, raw: Int, dt: Float) {
        var shot = opening
        // Normal speed. The callback restores the frame delta even
        // though player control and world movement are frozen.
        let effect = shot.tick(raw: raw, effective: raw, skip: skipRequested)
        if shot.footstep {
            // The whole walk is on concrete, floor type 1.
            let point = shot.key.position, pitch = PlayerFootsteps.pitches(on: 1, random: &random).low
            footsteps.append(
                StoryFootstep(
                    .harry(.concrete), at: point, volume: 64, pitch: pitch, player: point, camera: shot.camera))
        }
        skipRequested = false
        switch effect {
        case .start: openingAmbience = true
        case .loadCheryl: revealing = true
        case .exit(let skipped):
            if skipped { player.resumeOpening(at: shot.key) }
            cheryl = OpeningCheryl(collision: collision)
            completeEvent()
            startFollowing(returningFromOpening: true)
            return
        case .none: break
        }
        if shot.holding {
            player.update(dt, controls: [], running: false, collision: collision)
        }
        script = .opening(shot)
        camera = shot.camera
        return
    }

    private mutating func followPlayer(from before: TownPlayer, scripted: Bool, farView: Bool, dt: Float) {
        // Waypoint steering writes yaw directly. Only the two turn
        // actions set rotationSpeed.vy for the original camera.
        let turnRate: Float
        if scripted {
            switch player.action {
            case .turnLeft: turnRate = -7 * .pi / 8
            case .turnRight: turnRate = 7 * .pi / 8
            default: turnRate = 0
            }
        } else {
            turnRate = (player.yaw - before.yaw) / dt
        }
        let subject = CameraSubject(player, turnRate: turnRate)
        let oldView = roadCamera.pose
        let view = trail.follow(subject, pace: scripted ? .immediate : trailPace(brisk: farView), seconds: dt)
        let cut = roadCamera.update(view, seconds: dt, farView: farView, lens: lens)
        previousStep = (before, cut ? roadCamera.pose : oldView)
        recenterLook(after: subject, from: oldView, seconds: dt)
    }

    private mutating func moveFreeCamera(delta: Double, controls: Set<Control>, strength: SIMD2<Float>) {
        let x = controls.axis(.right, .left) * strength.x, z = controls.axis(.forward, .backward) * strength.y
        let y = controls.axis(.stepRight, .stepLeft)
        let speed: Float = map.location == .cafe ? 1.9 : 6
        let step = speed * Float(min(0.05, delta)) / max(1, sqrt(x * x + y * y + z * z))
        let yaw = camera.yaw
        camera.position += SIMD3(x * cos(yaw) + z * sin(yaw), y, x * sin(yaw) - z * cos(yaw)) * step
    }
}
