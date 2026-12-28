import SHCore
import SH1Assets
import Foundation
import simd

/// A loaded location, independent of the window and render loop.
package struct World: Sendable {
    package let map: MapScene
    package internal(set) var camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    package private(set) var controlling: Bool
    enum ActiveScript: Sendable {
        case opening(OpeningScene)
        case footsteps(FootstepsScene)
        case movie(ticks: Int)
        case spotted(CherylScene)
        case pursuit(PursuitScene)
        case message(MessageScene)
        case lighter(LighterScene)
        case lockedDoor(LockedDoorScene)
        case nightmare(NightmareScene)
        /// Callback 16, which only silences the map.
        case collapse
        case room(RoomChange)
        case map(LoadingShade)
        indirect case talk(CafeTalkScene)
        case item(ItemTakeScene)
        case paperMap(MapTakeScene)
        indirect case attack(AttackScene)
        case aftermath(AftermathScene)
        case remark(RemarkScene)
        case picture(PictureShow)
        case foundMap(PaperMapScene)
        /// The function of the map runs from the disc.
        case program(ProgramScene)
        /// The menu has everything that goes on.
        case saving
    }

    static let hz = 120
    /// Where the free camera starts in a map without a view of its own, in metres above the ground.
    private static let eyeHeight: Float = 1.65
    /// The gap where Cheryl disappears. func_800DC8D8.
    private static let alleySource = SIMD3<Float>(-57, 1, -47)
    /// Metres above the ground for the rattle of a locked door. func_800D9610.
    private static let doorSoundHeight: Float = 1.2
    /// Entry 1356 of the sound table has no trim.
    private static let lighterTrim = 0
    var script: ActiveScript?
    private var pursuit = CherylPursuit()
    private var confirmPrompt = false
    var skipButton = SkipButton()
    /// Cheryl vanishing at the end of the alley.
    package private(set) var alleyCue: CombatMix?
    package private(set) var doorCue: DoorCue?
    /// Harry striking the lighter.
    package private(set) var lighterCue: CombatMix?
    var storyMusic: StoryMusic?
    /// The volumes of ``MapScene/songs``. Nil while the map has not started it.
    /// A demo has no music: its recording leaves the volume of the song at nothing.
    package var musicMix: MusicMix? { isDemo ? nil : storyMusic?.mix }
    var events = EventDispatcher([])
    var activeEvent: MapEvent? { events.current }
    package var opening: OpeningScene? {
        if case let .opening(scene) = script { return scene }
        return nil
    }
    private var talk: CafeTalkScene? {
        if case let .talk(scene) = script { return scene }
        return nil
    }
    private var attack: AttackScene? {
        if case let .attack(scene) = script { return scene }
        return nil
    }
    /// The picture of a scene that has its own track for the camera.
    private var trackShot: SceneTrack.Shot? {
        talk?.shot ?? attack?.shot ?? carousel?.finale?.shot ?? carousel?.rescue?.shot ?? lastFight?.scene?.shot
    }
    /// What Harry carries besides his weapons.
    var belongings = Belongings()
    /// What the story of the café keeps. Nil elsewhere.
    var cafe: CafeStory?
    /// What a map keeps that has no story of its own in SHR. Nil in the others.
    var visit: MapVisit?
    /// The names of those who have made the game have the screen, and nothing else goes on.
    package internal(set) var staffRoll: StaffRollScene?
    /// Harry is dead, and nothing else goes on.
    var gameOver: GameOverScene?
    /// The end of the fight on the roof. Combat Test runs it without an event.
    var mothFall: MothFallScene?
    /// The fight on the merry-go-round and its scenes. Nil elsewhere.
    var carousel: CarouselFight?
    /// The fight with the Incubator or the Incubus and the scenes of its end. Nil elsewhere.
    var lastFight: LastFight?
    /// The hints that the player has seen. The host gives them to every world.
    package var seenTips = Set<Int>()
    /// What the game has kept by itself, in this map or before it. The host gives it to every world as well.
    package var autosave: SaveRecord?
    /// Why the game is over. The picture is black, and what comes before a game follows.
    package internal(set) var end: GameEnd?
    /// The saved games. The host gives them to every world, and keeps ``savedCard``.
    package var saveCard = SaveCard()
    /// The card after a save, since the last display update.
    package internal(set) var savedCard: SaveCard?
    /// The saved game that the player goes on with. The picture is black.
    package internal(set) var loadedGame: SaveRecord?
    /// `savegameCount` and `gameplayTimer`, the latter in seconds.
    var saveCount = 0, playTime = 0.0
    /// What the screen after the credits judges.
    var playthrough = Playthrough()
    /// Presses for a question or the end of the game, until a tick takes them.
    var presses = [PromptReader.Key]()
    private var heldDirections = Set<Control>()
    /// What the next map starts from. Nil if it begins anew.
    package internal(set) var departure: StorySave?
    /// The screen that has stopped the game.
    var menu: GameMenu?
    var menuInput = MenuInput()
    /// SysFlag_MenuActive. The music comes back once the picture has.
    var hasMenuMusic = false
    /// How loud everything is.
    package private(set) var masterVolume = MasterVolume()
    /// What the player has chosen in the options. The host gives it to every world, and keeps what changes.
    package var options = GameOptions() { didSet { followOptions() } }
    /// The pages that the host adds to the options.
    var settingsPages = [SettingsPage]()
    /// What the player has chosen there since the last display update.
    package internal(set) var settingsRequests = [SettingsRequest]()
    /// `gameDifficulty` of a new game. ``playthrough`` has the one that counts.
    private let firstDifficulty: CombatDifficulty
    /// What this map has started from.
    let arrival: StorySave?
    /// The door that closes behind Harry in a new map.
    private var closingDoor: StorySounds.Cue?
    /// Those whom a scene shows besides Harry.
    package var figures: [StoryFigure] {
        if let scene = lastFight?.scene { return scene.stage.figures }
        guard let cafe = map.cafe, let cybil = talk?.cybil, cybil.isVisible else { return programFigures }

        return [
            StoryFigure(
                model: cafe.cybil, position: cybil.place.position, yaw: cybil.place.yaw, sample: cybil.figure.sample,
                blend: cybil.figure.blend, hands: cybil.hands)
        ]
    }
    /// Whether a scene hides Harry's weapon, or gives him something else to hold.
    package var hidesWeapon: Bool { hidesHeldThings || visit?.heldItem != nil }
    /// What Harry holds in a scene.
    package var sceneItem: CharacterModel? {
        if lastFight?.scene?.stage.holdsBaby == true { return map.incubusEnding?.baby }
        if carousel?.rescue?.showsBottle == true { return map.finale?.rescue.bottle }
        if let visit, let item = visit.heldItem, !hidesHeldThings {
            return visit.heldModel ?? StoryItem(rawValue: item).weapon.flatMap { combatAssets?[$0].model }
        }

        return talk?.showsPistol == true ? combatAssets?[.handgun].model : nil
    }
    /// How loud Harry's steps are in a scene, Q8.
    private static let stepVolume = 64
    /// Set by Harry's death in the nightmare. The row for the next map waits for it.
    private static let deathFlag = 25
    /// Whether this is the practice encounter. The story has no enemies before its nightmare.
    package let isPractice: Bool
    /// The map that the story goes on in, once this one is over and the picture is black.
    package internal(set) var nextLocation: Location?
    /// Whether the nightmare has changed the end of the courtyard.
    package private(set) var hasChangedSector = false
    /// Whether the story has silenced this map for good.
    package private(set) var isSilenced = false
    /// Whether the camera stands where Harry does, or a scene goes on without him.
    package var hidesHarry: Bool {
        if let rescue = carousel?.rescue { return rescue.isEmpty }

        return switch script {
        case .nightmare(let scene): scene.hidesHarry
        case .program: hidesHarryInProgram
        default: lastFight?.scene?.stage.hidesHarry == true
        }
    }
    /// How far the light of the street has given way to the dark one, from 0 to 1.
    package var darknessWeight: Float { darkness.weight }
    package var spottedCheryl: Bool { events.flags.contains(4) }
    package var movieFrame: Int? {
        guard case let .movie(ticks) = script, isBlackForMovie else { return nil }

        return ticks * StoryMedia.fps / Self.hz
    }
    /// The story that SHR has written out changes over at once.
    private var isBlackForMovie: Bool { visit == nil || screen.isBlack }
    /// The voice of ``MapScene/media`` that begins.
    package internal(set) var voiceCue: Int?
    /// The voice that a function of the map or the fight has begun, by its number for SD_Call.
    package internal(set) var voiceCommand: Int?
    /// Whether the voice that is on has to stop.
    package internal(set) var stopsVoice = false
    /// How loud the voice is, as a share of its usual volume. It fades before another one begins.
    package var voiceLevel: Float { voices.level }
    var voices = VoiceStream()
    /// Whether a function of the map does not show what Harry holds: func_8003D03C.
    var hidesHeldThings = false
    /// Whether the scene of a function shows black bars, and whether it hides Harry.
    var framesProgram = false, hidesHarryInProgram = false
    /// Whether the camera has jumped since the functions of the map last looked.
    var hasCameraCut = false
    /// The effects of the scenes since the last display update.
    package internal(set) var sceneSounds = [StorySound]()
    /// Those that the host has not heard of yet, because a scene has ended between two updates.
    var lateSounds = [StorySound]()
    /// The picture of this tick. The player's look only turns the camera of a road.
    var eye: CameraPose {
        roadCamera.isDirected || roadCamera.isSelfView
            ? roadCamera.pose : manualLook.apply(to: roadCamera.pose, player: player, collision: collision)
    }
    var lens = EventLens()
    var combatClock = CombatClock()
    /// What shakes the controller. It goes on in the next map.
    package var vibration = Vibration()
    private var eventClock = EventClock(hz: World.hz)
    var skipRequested = false
    var screen = BlackScreen.clear
    package var blackOpacity: Double { screen.isWhite ? 0 : screen.opacity }
    /// The same with white, which adds to the picture.
    var whiteScreen = BlackScreen.clear
    package var whiteOpacity: Double { max(whiteScreen.opacity, screen.isWhite ? screen.opacity : 0) }
    /// The levels of 31 that every channel of the held picture has lost while another place loads.
    package var lostLevels: Int {
        switch script {
        case .room(let change): change.lostLevels
        case .map(let shade) where nextLocation == nil: shade.lostLevels
        default: 0
        }
    }
    /// The same of red, green and blue under the tint of a scene.
    package var tint: SIMD3<Int> { carousel?.rescue?.lostLevels ?? .zero }
    package private(set) var openingAmbience = false
    private var darkness = Darkness()
    package private(set) var darknessCue: Darkness.Cue?
    package private(set) var weather = StreetWeather()
    /// The looping rain, which sounds from where Harry stands.
    package private(set) var rainMix: CombatMix?
    private var rain = RainField()
    /// `nil` where it never snows.
    private var snow: SnowField?
    /// The walls of the last snow, for the next one.
    private var snowWalls = SnowWalls()
    /// Carries the snow. Only a mod brings wind, the original has none here.
    package var wind: AirFlow?
    package private(set) var lighter = Lighter()
    package private(set) var wheelchair = Wheelchair()
    package private(set) var insects = AlleyInsects()
    /// Nil where nothing burns.
    package internal(set) var pit: FirePit?
    /// The loop of the fire.
    package var pitMix: CombatMix? {
        guard pit?.isBurning == true else { return nil }

        return FirePit.mix(player: player.position, camera: camera)
    }
    /// Whether the loop of the wheel ends. After a menu it starts again.
    package var stopsWheel: Bool { wheelchair.isRemoved || isWorldHidden }
    /// The loop of the wheel, while Harry is close to it.
    package var wheelMix: CombatMix? { wheelchair.mix(player: player.position, camera: camera) }
    package private(set) var cheryl: OpeningCheryl?
    package var borderOpacity: Double { isWorldHidden ? 0 : isStaged && !isArenaEvent ? 1 : lens.shade }
    /// Whether the scenes of a fight own the bars, which come and go with them.
    private var isArenaEvent: Bool { carousel != nil || lastFight != nil }
    /// Text moves up while the black bars of a scene cover the lower edge.
    package var isFramed: Bool { isStaged || lens.isFramed }
    /// Whether a scene has the whole picture to itself.
    var isStaged: Bool { opening != nil || trackShot != nil }

    package func fieldOfView(gameplay: Float) -> Float {
        opening?.fov ?? (trackShot ?? windowShot).map { PALCamera.fov(projection: $0.projection) }
            ?? visit?.projection.map { PALCamera.fov(projection: $0) }
            ?? lens.fov(gameplay: gameplay)
    }

    package var inCutscene: Bool {
        activeEvent != nil || gameOver != nil || staffRoll != nil || mothFall != nil || carousel?.isInScene == true
            || lastFight?.isInScene == true || menu != nil
    }
    package var subtitle: String? {
        if let notice { return notice.subtitle }
        guard !isWorldHidden else { return nil }
        if let rescue = carousel?.rescue { return rescue.subtitle }

        return switch script {
        case let .opening(scene): scene.subtitle
        case let .footsteps(scene): scene.subtitle
        case let .spotted(scene): scene.subtitle
        case let .pursuit(scene): scene.subtitle
        case let .message(scene): scene.subtitle
        case let .lighter(scene): scene.subtitle
        case let .nightmare(scene): scene.subtitle
        case let .talk(scene): scene.subtitle
        case let .item(scene): scene.isAsking && scene.reader.rollout != nil ? scene.reader.prompt.text : nil
        case let .paperMap(scene): scene.isAsking && scene.reader.rollout != nil ? scene.reader.prompt.text : nil
        case let .attack(scene): scene.subtitle
        case let .aftermath(scene): scene.subtitle
        case let .foundMap(scene): scene.isAsking && scene.reader.rollout != nil ? scene.reader.prompt.text : nil
        case let .program(scene): scene.text.question?.prompt.text ?? scene.text.page?.text
        case .remark, .picture: page?.text
        case .movie, .lockedDoor, .collapse, .room, .map, .saving: nil
        case nil: lastFight?.scene?.subtitle
        }
    }
    /// The page of a message that waits for a button.
    package var page: StoryPage? {
        if let notice { return notice.page }

        return switch script {
        case let .message(scene): scene.page
        case let .remark(scene): scene.page
        case let .picture(scene): scene.page
        case let .program(scene): scene.text.page
        default: nil
        }
    }
    /// How much of the subtitle has been typed.
    package var subtitleLength: Int {
        if let notice { return notice.rollout?.length ?? 0 }
        if let rescue = carousel?.rescue { return rescue.rollout?.length ?? 0 }

        let rollout: TextRollout? =
            switch script {
            case let .opening(scene): scene.rollout
            case let .footsteps(scene): scene.rollout
            case let .spotted(scene): scene.rollout
            case let .pursuit(scene): scene.rollout
            case let .message(scene): scene.rollout
            case let .lighter(scene): scene.rollout
            case let .nightmare(scene): scene.rollout
            case let .talk(scene): scene.rollout
            case let .item(scene): scene.reader.rollout
            case let .paperMap(scene): scene.reader.rollout
            case let .attack(scene): scene.rollout
            case let .aftermath(scene): scene.rollout
            case let .remark(scene): scene.rollout
            case let .picture(scene): scene.rollout
            case let .foundMap(scene): scene.reader.rollout
            case let .program(scene): scene.text.rollout
            case .movie, .lockedDoor, .collapse, .room, .map, .saving: nil
            case nil: lastFight?.scene?.rollout
            }
        return rollout?.length ?? 0
    }
    private var feet = PlayerFootsteps()
    /// Without an encounter. See ``sharedRandom``.
    var random = CombatRandom()
    /// Where the random numbers are now. The next map goes on with them.
    package var sharedRandom: CombatRandom { encounter?.scene.field.random ?? random }
    /// Footsteps since the last display update, in simulation order.
    package private(set) var footsteps: [StoryFootstep] = []
    private var clock = SimulationClock(hz: World.hz)
    /// Seconds for what the picture moves by itself. They stand still with the world.
    package private(set) var sceneTime = 0.0
    package var visiblePlayer: TownPlayer? {
        guard controlling else { return nil }
        return opening?.actor(player) ?? player
    }
    package var raindrops: [RainDrop] {
        weather.drops > 0 && isUnderSky ? rain.drops(at: weather.pictureFraction) : []
    }
    /// Whether the room lets any snow or rain in.
    private var isUnderSky: Bool { SnowWalls.open(visit?.room ?? 0, of: map.location) }
    package var hasSnow: Bool { snow != nil }
    package var snowflakes: [SnowFlake] { isBlindToSnow ? [] : snow?.flakes ?? [] }
    /// The distance from the camera beyond which the flakes cover the picture. Nil where they never do.
    package var snowCover: Float? { snow?.cover }
    /// How much farther away than they are the picture sorts the flakes, in metres.
    package var snowSetback: Float { snow?.walls.setback ?? 0 }
    /// What the functions of the map draw themselves. Nil in a map without a story of its own.
    package var particles: ParticlePicture? { visit?.program.particles }
    /// The televisions that the functions of the mall draw.
    package var televisions: [TelevisionScreen] { visit?.program.televisions ?? [] }
    /// The ground that the functions of the resort and of the lighthouse draw.
    package var paintedGround: PaintedGround? { visit?.program.ground }

    /// The light that a map lays over the picture itself.
    package var screenShapes: [ScreenShape] { visit?.program.shapes ?? [] }

    /// The keys that Harry has here besides those of every map. A scene can load others.
    package var heroKeys: HeroKeys? { visit?.heroKeys ?? map.heroKeys }

    /// Whether a scene keeps the rays of the lamp out of the picture.
    package var hidesFlare: Bool { visit?.hidesFlare ?? false }
    /// The color of the drops where the map has a light of its own, WorldEnv_SnowRainColorGet. Those of a sewer shine
    /// half as bright again.
    package var rainColor: SIMD3<Int>? {
        guard let lights = visit?.lights else { return nil }

        let color = encounter?.scene.night?.isOn == false ? lights.off.rain : lights.on.rain
        return map.location.hasDrips ? color &* 3 / 2 : color
    }
    package var defaultFOV: Float {
        guard controlling else { return 66 }
        return PALCamera.fov()
    }

    /// Plays instead of the player: ``World/play(_:)``.
    var demo: DemoPlayback?
    /// The seconds of the last tick.
    private var tickLength: Double { demo.map { Double($0.step.seconds) } ?? clock.step }

    var collision: TownCollision
    var player: TownPlayer
    var roadCamera: RoadCamera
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
    var previousStep: (player: TownPlayer, camera: CameraPose)?

    /// Present Harry and the camera on the same clock, one simulation tick
    /// behind wall time. Live mouse input still applies immediately.
    package var presentation: (player: TownPlayer?, camera: CameraPose) {
        guard controlling, !isStaged, let old = previousStep else {
            return (visiblePlayer, camera)
        }
        let t = demo?.fraction ?? clock.fraction
        let actor = player.interpolated(from: old.player, fraction: t, step: tickLength)
        let view = old.camera.interpolated(to: roadCamera.pose, fraction: t)
        guard !roadCamera.isDirected, !roadCamera.isSelfView else { return (actor, view) }

        return (actor, manualLook.apply(to: view, player: actor, collision: collision, fraction: t))
    }

    // Keep the entire encounter off small worker stacks. The story
    // has none before its nightmare. A single-element buffer gives snapshots native
    // copy-on-write semantics, including nested scene mutations.
    struct Encounter: Sendable {
        private var storage: ContiguousArray<CombatScene>

        init(_ value: CombatScene) { storage = [value] }

        var scene: CombatScene {
            _read { yield storage[0] }
            _modify { yield &storage[0] }
        }
    }

    var encounter: Encounter?
    /// The children of the nightmare before it. Stalker_Control_1 gives them no picture, no body and no voice.
    private var children = [any CombatEnemy]()
    var sleepingChildren: Int { children.count }
    package let combatAssets: CombatAssets?
    package var combat: CombatScene? { encounter?.scene }
    /// The state of the practice encounter.
    package var combatStatus: CombatStatus? { isPractice ? combat?.status : nil }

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

    /// The rounds of the story are counted.
    package mutating func setUnlimitedAmmunition(_ enabled: Bool) {
        guard isPractice else { return }

        encounter?.scene.arms.ammunition.unlimited = enabled
    }

    package mutating func toggleFlashlight() {
        if controlling { encounter?.scene.toggleFlashlight() }
    }

    package mutating func stopCombatInput() { encounter?.scene.stop() }

    /// - Parameter isPractice: Whether the assets are for the practice encounter. The story needs them for its
    ///   nightmare, and leaves it out without them.
    /// - Parameter rules: The settings of the practice encounter.
    /// - Parameter difficulty: For a new game. What Harry brings has one of its own.
    /// - Parameter arrival: What Harry brings from the map before this one.
    package init(
        map: MapScene, combatAssets: CombatAssets? = nil, isPractice: Bool = true, rules: CombatRules? = nil,
        difficulty: CombatDifficulty = .normal, arrival: StorySave? = nil
    ) {
        // A second start from here begins the song over.
        var start = arrival
        start?.music = nil
        self.arrival = start
        firstDifficulty = difficulty
        self.combatAssets = combatAssets
        self.isPractice = isPractice && combatAssets != nil
        self.map = map
        roadCamera = RoadCamera(zones: map.cameraZones)
        collision = TownCollision(map: map)
        player = TownPlayer(collision: collision, opening: map.opening)
        controlling = true
        restart(rules: rules, from: arrival)
        closingDoor = arrival.flatMap { save in
            guard let story = map.story else { return save.door == .door ? .doorCloses : nil }

            return story.sounds(of: save.door).closes
        }
    }

    /// What the main menu goes back to if the game keeps nothing before its end. Nil for a map that begins on its own.
    package var visitRecord: SaveRecord? {
        arrival.map { SaveRecord($0, in: map.location.name, at: Self.unnamedPlace) }
    }
    /// Whether the player can leave for the main menu. A save has to reach the card first.
    package var canBeLeft: Bool { saveScreen?.isBusy != true }

    /// The picture comes up from black, after a map that has ended in it. A movie has the screen to itself, and what
    /// follows it fades in on its own.
    package mutating func fadeIn() {
        screen = .black
        if movieFrame == nil { screen.start(.reveals) }
    }

    /// A new game takes over the random numbers of the main menu.
    package mutating func goOn(with random: CombatRandom) { self.random = random }

    /// - Parameter save: What the map starts with. Nil for its beginning.
    mutating func restart(rules: CombatRules? = nil, from save: StorySave? = nil) {
        if let save, !beginsCafe(with: save) {
            player.place(at: save.position, facing: save.yaw, collision: collision)
        }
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
        snow = nil
        snowWalls = SnowWalls()
        startWeather(map.climate.weather, in: 0)
        lighter = Lighter()
        wheelchair = Wheelchair()
        insects = AlleyInsects()
        pit = map.fire == nil ? nil : FirePit()
        pursuit = CherylPursuit()
        let unlimited = encounter?.scene.arms.ammunition.unlimited ?? true
        var settings =
            rules ?? encounter?.scene.arms.rules ?? CombatRules(opponents: .first(at: map.location))
        settings.aim.dark = false
        encounter = nil
        if isPractice, let combatAssets {
            if let start = settings.opponents.start {
                player.place(at: start.place, facing: start.yaw, collision: collision)
            }
            encounter = Encounter(
                CombatScene(
                    collision: collision, rig: CombatRig(combatAssets), rules: settings, player: player,
                    lamp: settings.opponents.lamp ?? map.lamp))
        }
        if isPractice { encounter?.scene.arms.ammunition.unlimited = unlimited }
        let options = activeOptions
        encounter?.scene.follow(options)
        cafe = map.cafe == nil ? nil : CafeStory()
        visit = nil
        carousel = isPractice && map.location == .carousel ? CarouselFight() : nil
        belongings = Belongings()
        if carousel != nil { belongings.take(.unknownLiquid) }
        saveCount = 0
        playTime = 0
        playthrough = Playthrough(difficulty: firstDifficulty)
        gameOver = nil
        end = nil
        staffRoll = nil
        mothFall = nil
        lastFight =
            isPractice && map.location == .nowhere
            ? LastFight(settings.opponents == .incubus ? .incubus : .incubator) : nil
        whiteScreen = .clear
        presses = []
        departure = nil
        menu = nil
        menuInput = MenuInput()
        hasMenuMusic = false
        openingAmbience = isPractice && map.opening != nil
        storyMusic =
            map.songs.isEmpty || isPractice && !map.location.isArena
            ? nil
            : StoryMusic(
                map.location.name, songs: map.songs.map(\.number),
                first: firstSong)
        nextLocation = nil
        isSilenced = false
        voiceCue = nil
        voiceCommand = nil
        voices = VoiceStream()
        hidesHeldThings = false
        framesProgram = false
        hidesHarryInProgram = false
        stopsVoice = false
        sceneSounds = []
        lateSounds = []
        feet = PlayerFootsteps()
        cheryl = nil
        screen = map.events.isEmpty || isPractice ? .clear : .black
        let rows = isPractice ? [] : map.story?.playableRows ?? map.events
        let hasNightmare = combatAssets != nil && map.nightmare != nil
        // A row that nothing can answer stays out of the scan, so that the others still work: the nightmare without its
        // enemies.
        events = EventDispatcher(
            rows.filter { hasNightmare || $0.callback != .nightmare }, flags: save?.flags ?? [])
        script = nil
        confirmPrompt = false
        footsteps = []
        if let save { resume(save) }
        startVisit(from: save)
        // The functions of the map start their loops as Harry arrives, before the first picture has a sound.
        lateSounds = sceneSounds
        sceneSounds = []
        // Prime the first image without committing the callback's entry flag.
        _ = events.beginTick(at: player.groundPosition, yaw: player.yaw)
        prepareSelection()
        if let opening {
            camera = opening.camera
        } else {
            startFollowing(throughDoor: save?.hasDoorCamera == true)
        }
    }

    mutating func prepareSelection() {
        guard case let .selected(row) = events.state else { return }

        if let track = map.opening {
            prepare(row, of: track)
        } else if let cafe = map.cafe {
            prepare(row, of: cafe)
        } else if let story = map.story {
            prepare(row, of: story)
            switch script {
            case .message, .room, .map, nil: break
            default: manualLook = CameraLook(style: manualLook.style)
            }
        }
        if !isFrozen { releaseMotor() }
    }

    private mutating func prepare(_ row: MapEvent, of cafe: CafeTrack) {
        switch row.target {
        case .movie where map.media != nil: script = .movie(ticks: 0)
        case .cafe(.awakening): script = .talk(CafeTalkScene(cafe))
        case .cafe(.drink): ask(.healthDrink, for: .healthDrink, flag: row.completeFlag)
        case .cafe(.knife): ask(.knife, for: .knife, flag: row.completeFlag)
        case .cafe(.flashlight): ask(.flashlight, for: .flashlight, flag: row.completeFlag)
        case .cafe(.radio): ask(.radio, for: .radio, flag: row.completeFlag)
        case .cafe(.map): script = cafe.prompts[.map].map { .paperMap(MapTakeScene($0)) }
        case .cafe(.attack) where encounter != nil:
            keepAutosave()
            script = .attack(AttackScene(cafe))
        case .cafe(.aftermath): script = .aftermath(AftermathScene(cafe))
        case .message(let id):
            script = .message(MessageScene(cafe.pages(from: id).map { StoryPage($0) }))
            return
        case .map(_, _, let sound):
            script = .map(LoadingShade())
            if sound == .door { playDoor(.doorOpens) }
            return
        case .save(let place):
            startSaving(at: place)
            return
        default: break
        }
        guard script != nil else {
            events.suspendSelection()
            return
        }

        manualLook = CameraLook(style: manualLook.style)
    }

    private mutating func prepare(_ row: MapEvent, of track: OpeningTrack) {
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
            script = .message(
                MessageScene(
                    track.pages(from: OpeningTrack.deadEndMessage).map { StoryPage($0) }, stopsFirst: true))
            return
        case .callback(.darkness):
            script = .lighter(LighterScene(track))
        case .callback(.lockedDoor):
            script = .lockedDoor(LockedDoorScene())
            return
        case .callback(.nightmare):
            script = .nightmare(NightmareScene(track))
        case .callback(.collapse):
            script = .collapse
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
            script = .message(MessageScene(track.pages(from: id).map { StoryPage($0) }))
            return
        case .map where encounter != nil:
            script = .map(LoadingShade())
            return
        case .save(let place):
            startSaving(at: place)
            return
        case .movie, .setFlag, .map, .cafe, .function:
            events.suspendSelection()
            return
        }
        manualLook = CameraLook(style: manualLook.style)
    }

    package mutating func interact() {
        guard controlling else { return }
        if takesPresses {
            presses.append(.accept)
        } else if awaitsConfirmation {
            confirmPrompt = true
        } else if subtitle != nil {
            completeLine()
        } else {
            events.requestAction()
        }
    }

    /// Shows the rest of a voiced line. Most of them end on their own.
    mutating func completeLine() {
        if var rescue = carousel?.rescue {
            rescue.completeLine()
            carousel?.stage = .rescues(rescue)
            return
        }

        switch script {
        case .opening(var scene):
            scene.completeLine()
            script = .opening(scene)
        case .footsteps(var scene):
            scene.completeLine()
            script = .footsteps(scene)
        case .spotted(var scene):
            scene.completeLine()
            script = .spotted(scene)
        case .nightmare(var scene):
            scene.completeLine()
            script = .nightmare(scene)
        case .talk(var scene):
            scene.completeLine()
            script = .talk(scene)
        case .attack(var scene):
            scene.completeLine()
            script = .attack(scene)
        case .aftermath(var scene):
            scene.completeLine()
            script = .aftermath(scene)
        default:
            guard var scene = lastFight?.scene else { return }

            scene.completeLine()
            lastFight?.stage = .plays(scene)
        }
    }

    /// The song that a fight starts with, if that is not the first one of the map.
    private var firstSong: Int? {
        if carousel != nil { return AmusementParkMusic.carouselSong }
        return lastFight?.boss == .incubus ? FinaleMusic.incubusSong : nil
    }

    private var awaitsConfirmation: Bool {
        if case .picture(let scene) = script { return scene.awaitsConfirmation }
        return readsText
    }

    /// Whether a text of the map waits for the player. ``skipCutscene()`` turns its page as well.
    private var readsText: Bool {
        switch script {
        case .pursuit(let scene): scene.subtitle != nil
        case .message(let scene): scene.subtitle != nil
        case .lighter(let scene): scene.subtitle != nil
        case .remark(let scene): scene.page != nil
        case .picture(let scene): scene.page != nil
        default: false
        }
    }

    /// Whether a text, a question or a picture waits for the player.
    package var awaitsAnswer: Bool { takesPresses || awaitsConfirmation || subtitle != nil }

    mutating func takeConfirmation() -> Bool {
        defer { confirmPrompt = false }
        return confirmPrompt || readsText && skipButton.repeats()
    }

    /// The button that skips a scene has gone down or up. A text goes on as long as it is down. It answers a question only
    /// if it accepts as well, as START does.
    package mutating func skipKey(down: Bool) { skipButton.set(down: down) }

    /// Says no to a question. A text takes it for any other press.
    package mutating func decline() {
        if takesPresses {
            presses.append(.decline)
        } else if awaitsConfirmation {
            confirmPrompt = true
        } else if subtitle != nil {
            completeLine()
        }
    }

    mutating func completeEvent() {
        // He has kept his pose until now.
        if isFrozen { releaseMotor() }
        encounter?.scene.standReady()
        script = nil
        confirmPrompt = false
        events.returnToGameplay(at: player.groundPosition, yaw: player.yaw)
        prepareSelection()
    }

    /// Whether the scene stops its voices itself, once the player can hurry them.
    package var endsVoices: Bool {
        if case .program = script { return true }
        // The café does it once the picture is black.
        return map.location == .cafe
    }

    package mutating func skipCutscene() {
        // The original has no way to skip these.
        switch carousel?.stage {
        case .disarms, .ends: return
        case .rescues:
            skipRequested = true
            return
        case .dies:
            // It takes the press only while the last picture stays.
            skipRequested = true
            return
        default: break
        }
        guard mothFall == nil, lastFight?.scene == nil else { return }

        if case .program = script {
            presses.append(.skip)
            return
        }

        if takesPresses {
            // A question wants an answer, but the rest of its text can show at once.
            presses.append(.skip)
            return
        }
        if isStaged {
            skipRequested = true
            return
        }
        switch script {
        case .message, .lighter, .remark, .picture:
            confirmPrompt = confirmPrompt || readsText
            return
        // Neither the voice over the bird nor a door can be hurried.
        case .aftermath: return
        case .map where map.opening == nil: return
        case .room where visit != nil: return
        default: break
        }

        if movieFrame != nil {
            // The movie player returns to the queued callback on skip.
            _ = events.beginTick(at: player.groundPosition, yaw: player.yaw)
            endMovie()
            return
        }
        finishForExploration()
    }

    /// The debug camera can leave even while OPEN is loading.
    mutating func finishForExploration() {
        closeMenu()
        guard inCutscene, gameOver == nil else { return }

        cutVoice()
        guard mothFall == nil else {
            finishMothFall()
            return
        }
        guard carousel?.isInScene != true else {
            screen = .clear
            finishCarousel()
            return
        }
        guard lastFight?.isInScene != true else {
            screen = .clear
            finishLastFight()
            return
        }

        skipRequested = false
        screen = .clear
        if opening != nil { cheryl = OpeningCheryl(collision: collision) }
        // Host shortcut. Commit each selected row in order and run the
        // remaining waypoint logic silently to preserve the normal exit pose.
        while let active = script {
            _ = events.beginTick(at: player.groundPosition, yaw: player.yaw)
            switch active {
            case .opening, .movie, .message, .lockedDoor, .item, .paperMap, .remark, .picture, .foundMap,
                .saving:
                break
            case .attack(let scene): finish(scene)
            case .program(let scene): finish(scene)
            case .aftermath: finishAftermath()
            case .nightmare(var scene):
                changeSector()
                var timer = EventClock(hz: Self.hz)
                for _ in 0..<(Self.hz * 60) {
                    if scene.tick(
                        raw: timer.tick(), eyes: player.position, voices: nil, player: &player, collision: collision)
                    {
                        break
                    }
                }
                wakeChildren()
            case .collapse: silence()
            case .talk: leaveTalk()
            case .map:
                leaveMap()
                return
            case .room(let change):
                enter(change)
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
                spawnChildren()
            case let .footsteps(scene):
                scene.skip(player: &player, collision: collision)
            case .spotted(var scene):
                var timer = EventClock(hz: World.hz)
                for _ in 0..<(Self.hz * 60) {
                    if scene.tick(
                        raw: timer.tick(), seconds: clock.step, voices: nil, player: &player, collision: collision)
                    {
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
            if hasChangedSector {
                hasChangedSector = false
                collision = TownCollision(map: map)
            }
            player = TownPlayer(collision: collision, opening: map.opening)
            player.habits = WalkingHabits(activeOptions)
            restart(rules: combatRules)
        } else {
            camera =
                switch map.location {
                case .cafe: CameraPose(position: [3.4, 1.55, -265.9], yaw: 0.08, pitch: 0.12)
                case .opening: CameraPose(position: [-5.5, 1.65, -155.5], yaw: .pi, pitch: 0.1)
                case .town: CameraPose(position: [18.7, 1.65, -51.5], yaw: 0.42, pitch: -0.07)
                case .boilerRoom: CameraPose(position: [19.7, 1.65, 26.5], yaw: 0, pitch: 0)
                default: CameraPose(position: player.position + [0, Self.eyeHeight, 0], yaw: player.yaw, pitch: 0)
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

    /// - Parameter throughDoor: Whether the camera waits in the door that Harry has come through.
    mutating func startFollowing(returningFromOpening: Bool = false, throughDoor: Bool = false) {
        lens = EventLens()
        if returningFromOpening { lens.returnFromOpening() }
        roadCamera = RoadCamera(zones: map.cameraZones, entrance: throughDoor ? doorSway : nil)
        previousStep = nil
        manualLook = CameraLook(style: manualLook.style)
        steering = CameraSteering()
        bridge = IntentBridge()
        retreat = Retreat()
        trail = CameraTrail()
        let subject = encounter?.scene.cameraSubject(player, turnRate: 0, elapsed: 0) ?? CameraSubject(player)
        pursuit.command.map { roadCamera.apply($0) }
        if let arrival = visit?.arrivalShot {
            visit?.arrivalShot = nil
            roadCamera.apply(.part(arrival))
            roadCamera.update(withHead(subject), seconds: 0, lens: lens)
            roadCamera.apply(.release(cuts: false))
        }
        if let shot = visit?.shot, !shot.isEmpty { roadCamera.apply(.part(shot)) }
        aimCarousel(looksAhead: false, isNew: true, seconds: 0)
        roadCamera.update(withHead(subject), seconds: 0, lens: lens)
        camera = roadCamera.pose
    }

    /// vcMakeIdealCamPosForThroughDoorCam asks for the hospital, HP and HU, and for the last maps, ER2.
    private var doorSway: CameraDoor.Sway {
        let isNarrow = ["HP", "HU"].contains(map.area?.tag) || map.location.isInLastChapter
        return isNarrow ? .narrow : .standard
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
    private mutating func enter(_ change: RoomChange) {
        let entry = change.entry, door = activeEvent
        script = nil
        cheryl = nil
        feet = PlayerFootsteps()
        pursuit.releaseCamera()
        player.place(at: entry.position(from: player.groundPosition), facing: entry.yaw, collision: collision)
        events.enterRoom()
        entry.paperMap.map { belongings.paperMap = $0 }
        door.map { changeRoom(through: $0) }
        children = []
        if NightmareScene.isCourtyard(entry.position) { spawnChildren() }
        startFollowing(throughDoor: entry.hasDoorCamera)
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
        switch activeEvent?.target {
        case .callback, .function: return true
        default: return false
        }
    }

    /// WorldEnv_IsWorldLit. The new light of the lighter counts from the moment its flame appears.
    var isLit: Bool {
        guard visit == nil else { return encounter?.scene.night?.environment.isDark != true }

        return !darkness.isDark || lighter.flame != nil
    }

    private var darknessPace: Darkness.Pace {
        switch activeEvent?.target {
        case .callback: .callback
        default: .gameplay
        }
    }

    /// The rest of Map_WorldObjectsUpdate, after the event of the tick.
    private mutating func updateDarkness(raw: Int, pace: Darkness.Pace) {
        guard let path = map.opening?.darknessPath else { return }

        let cue = darkness.update(raw: raw, pace: pace, at: player.groundPosition, path: path, events: &events)
        if let cue { darknessCue = cue }
        if cue == .deepens { weather.startRain() }
        lighter.update(raw: raw, flickers: events.flags.contains(LighterScene.litFlag), random: &random)
        updateRain(raw: raw)
    }

    private mutating func updateRain(raw: Int) {
        let eye = eye, height = missingGround, isUnderSky = isUnderSky
        weather.advance(raw: raw) { weather in
            guard isUnderSky else { return }

            rain.step(weather, camera: eye) { (collision.ground($0) ?? height, collision.material(at: $0)) }
        }
        rainMix = (map.location.hasRainSound ? weather.rainAttenuation : nil).map {
            CombatMix(attenuation: $0, balance: CombatMix.pan(player.position, eye))
        }
    }

    // MARK: - Nightmare

    /// WorldMap_ChunkSet. The end of the courtyard is another place from here on.
    private mutating func changeSector() {
        guard !hasChangedSector, let change = map.nightmare else { return }

        hasChangedSector = true
        collision = TownCollision(map: map, after: change)
        wheelchair.remove()
    }

    /// MapEvent_GreyChildrenSpawn, at the end of the lighter scene and whenever Harry comes back to the courtyard.
    private mutating func spawnChildren() {
        guard let combatAssets, map.nightmare != nil, encounter == nil, children.isEmpty,
            events.flags.contains(LighterScene.litFlag)
        else { return }

        children = NightmareScene.children(on: collision, difficulty: difficulty, assets: combatAssets)
    }

    /// Only the children that are there wake up.
    private mutating func wakeChildren() {
        guard encounter == nil, !children.isEmpty, let combatAssets else { return }

        defer { children = [] }

        encounter = Encounter(
            CombatScene(
                enemies: children, rig: CombatRig(combatAssets),
                light: isLit ? .lamp : .dark, random: random, difficulty: difficulty, location: map.location))
        followOptions()
    }

    /// The rooms that the town of SHR covers have no rule of their own, so the scene leaves their number out.
    mutating func tickMusic(isDead: Bool) {
        guard var music = storyMusic else { return }

        var scene = MusicScene(flags: events.flags, song: music.song)
        scene.isDead = isDead
        scene.boss = encounter?.scene.boss ?? stagedBoss ?? scene.boss
        if isPractice {
            switch map.location {
            case .mall: scene.enterWormFight()
            case .roof: scene.enterMothFight(harry: CombatSpace.native(player.position))
            case .carousel: scene.enterCarouselFight()
            case .nowhere: scene.enterLastFight(with: encounter?.scene.arms.rules.opponents)
            default: break
            }
        }
        describe(&scene)
        describeMenu(&scene)
        if isFrozen { scene.holdsTime = menu?.hidesWorld != true }
        music.tick(&scene)
        storyMusic = music
        events.replaceFlags(with: scene.flags)
    }

    private mutating func silence() {
        isSilenced = true
        storyMusic = nil
    }

    /// A script moves Harry with the story's own controls. His body stays where he has fallen.
    mutating func releaseMotor() {
        guard encounter?.scene.injury.dead == false else { return }

        let body = encounter?.scene.fullBody, torso = body == nil ? encounter?.scene.torsoPose : nil
        encounter?.scene.standDown()
        guard player.motor != nil, encounter?.scene.injury.reacting != true else { return }

        player.leaveEncounter(body: body, torso: torso, collision: collision)
    }

    /// The enemies go on around an event, but not behind a picture, a map or a riddle: GameState_InGame_Update leaves the
    /// whole world out then. The encounter runs by itself while Harry is free.
    private mutating func updateEnemies(raw: Int) {
        guard script != nil, encounter != nil, !isFrozen, !hidesWorld, gameOver == nil, !holdsFrames,
            nextLocation == nil
        else { return }

        admitEnemies()
        let step = combatStep(raw: paced(raw))
        collision.gatherCeilings(around: ceilingCenter)
        encounter?.scene.tickEnemies(
            step, player: player, collision: collision, camera: camera, demoSeed: demo?.seed)
    }

    /// Harry among the children. His own controls stay, but now others stand in his way.
    private mutating func advanceEncounter(
        raw: Int, dt: Float, controls: Set<Control>, stick: PlayerStick, running: Bool
    ) {
        let heading = heading(controls: controls, stick: stick, running: running, seconds: dt)
        let step = combatStep(raw: raw)
        fight(step, controls: controls, stick: stick, heading: heading, running: running)
        followLastBoss(step)
        guard encounter?.scene.injury.dead == true else { return }

        guard map.location == .opening else {
            if encounter?.scene.fallIsOver == true { beginGameOver() }
            return
        }

        // Map_RoomBgmInit clears it at every update of a dead Harry.
        events.clearFlag(CrashSiteMusic.firstBoxFlag)
        if encounter?.scene.fallIsOver == true { events.setFlag(Self.deathFlag) }
    }

    private mutating func advanceNightmare(_ incoming: NightmareScene, raw: Int) {
        var scene = incoming
        if !hasChangedSector {
            changeSector()
            darknessCue = .nightmare
        }

        let eyes = combatAssets?.eyes(player.sample, position: player.position, heading: player.yaw)
        let done = scene.tick(
            raw: raw, eyes: eyes ?? player.position, voices: voices.state, player: &player, collision: collision)
        if scene.stopsVoice { voices.stop() }
        if let cue = scene.voice { speak(cue: cue) }
        scene.command.map { roadCamera.apply($0) }
        guard done else {
            script = .nightmare(scene)
            return
        }

        wakeChildren()
        completeEvent()
    }

    /// The picture stays black until the host has loaded the next map.
    private mutating func advanceMap(_ incoming: LoadingShade, raw: Int) {
        var shade = incoming
        if shade.isStarting {
            previousStep = nil
        }

        let isOver = shade.tick(raw: raw)
        script = .map(shade)
        if isOver { leaveMap() }
    }

    /// The host loads the map of the row that is on.
    private mutating func leaveMap() {
        screen = .black
        guard case let .map(id, entry, sound) = activeEvent?.target else { return }

        nextLocation = Location(mapID: id)
        entry.paperMap.map { belongings.paperMap = $0 }

        let isAlley = map.location == .opening
        departure = saveStory(
            at: entry.position(from: player.groundPosition), facing: entry.yaw,
            hasDoorCamera: !isAlley && entry.hasDoorCamera)
        // The café begins with a movie.
        guard !isAlley else { return }

        departure?.door = sound
        departure?.music = storyMusic
    }

    // MARK: - Café

    private mutating func advanceTalk(_ incoming: CafeTalkScene, raw: Int) {
        var scene = incoming
        let ear = camera
        scene.tick(raw: raw, skip: skipRequested, screen: screen, voices: voices.state, player: &player)
        skipRequested = false
        script = .talk(scene)
        camera = CameraPose(scene.shot)
        for noise in scene.noises { play(noise, heardFrom: ear) }
        for effect in scene.effects {
            switch effect {
            case .fade(let fade): screen.start(fade)
            case .speak(let message): speak(cue: CafeTrack.voice(of: message))
            case .prepareVoice(let message): prepareVoice(cue: CafeTrack.voice(of: message))
            case .stopVoice: voices.stop()
            // His pockets are filled as control returns, which a skip also comes to.
            case .giveHandgun: break
            case .leave:
                leaveTalk()
                completeEvent()
                startFollowing(returningFromOpening: true)
            }
        }
    }

    /// Player_ControlUnfreeze(false), and the flag for everything that comes after the talk.
    private mutating func leaveTalk() {
        guard let end = map.cafe?.talk.place(of: "HERO", at: SceneTimer.pictures(CafeTalkScene.lastPicture)) else {
            return
        }

        player.place(
            at: [end.position.x, end.position.z], facing: end.yaw, collision: collision, blendToIdle: true)
        events.setFlag(CafeFlag.talkEnded)
        storyMusic?.fadeOut()
        armHarry()
    }

    mutating func play(_ noise: SceneNoise, heardFrom ear: CameraPose) {
        switch noise.source {
        case .sound(let cue):
            let mix = CombatMix(
                source: noise.position, volume: noise.volume, pitch: nil, trim: 0, player: player.position,
                camera: ear, attenuate: noise.fades)
            sceneSounds.append(StorySound(cue: cue, mix: mix))
        case .harryStep, .cybilStep:
            let floor = collision.material(at: [noise.position.x, noise.position.z])
            let pitch = PlayerFootsteps.pitches(on: floor, random: &random).low
            let cue = PlayerFootsteps.sound(on: floor)
            let walker: StoryFootstep.Walker = if case .harryStep = noise.source { .harry(cue) } else { .cybil(cue) }
            footsteps.append(
                StoryFootstep(
                    walker, at: noise.position, volume: noise.volume, pitch: pitch, player: player.position,
                    camera: ear))
        }
    }

    // MARK: - Alley

    /// What moves in the alley whatever Harry does.
    private mutating func updateAlley(raw: Int) {
        guard map.opening != nil, !isFrozen else { return }

        wheelchair.update(raw: raw, player: player.groundPosition)
        if wheelchair.hasStarted { openingAmbience = false }
        insects.update(raw: raw, player: player.groundPosition, flame: player.lighterHand)
    }

    /// The height where Collision_SurfaceGet finds no surface. The other places know their ground in the streets only.
    private var missingGround: Float { visit == nil ? player.position.y : -8 }

    /// Particle_EnvironmentSet and WeatherParticle_SystemUpdate as a room loads, or in a scene that changes the weather.
    mutating func startWeather(_ kind: MapClimate.Weather, in room: Int) {
        guard map.location.hasWeather else {
            snow = nil
            return
        }

        weather = StreetWeather(kind)
        if let last = snow?.walls { snowWalls = last }
        // The walls of the last room stay where the new one has none.
        snowWalls.enter(room, of: map.location)
        rain = RainField(
            isUnderWay: weather.drops > 0, manner: RainField.Manner(map.location), wall: snowWalls.walls.last)
        guard weather.flakes > 0 else {
            snow = nil
            return
        }

        snow = SnowField(walls: snowWalls, manner: map.location == .schoolAfter ? .school : .usual)
    }

    /// sharedFunc_800D0B18_0_s00(6) in a scene: the snow slowly turns into rain.
    mutating func beginRain() { weather.startRain() }

    /// WeatherParticle_SystemUpdate in the last scene, where the ground goes by under Harry.
    mutating func streamSnow(isOn: Bool, seconds: Double) {
        guard isOn else {
            if snow?.stream != nil { snow = nil }
            return
        }

        if snow == nil { snow = SnowField(stream: .escape) }
        snow?.advance(seconds: seconds, weather: weather, camera: camera) { _ in 0 }
    }

    /// Player_FootstepSfxPlay in a scene of the last fights.
    mutating func step(at place: SIMD3<Float>) {
        play(SceneNoise(source: .harryStep, position: place, volume: Self.stepVolume), heardFrom: camera)
    }

    private mutating func updateSnow(seconds: Double) {
        guard !isFrozen, !hidesWorld, !isBlindToSnow else { return }

        if visit != nil && (snowsInLastRoom || snow?.stream != nil) {
            streamSnow(isOn: snowsInLastRoom, seconds: seconds)
        }
        guard snow?.stream == nil else { return }

        let harry = CombatSpace.native(player.position), room = visit?.room ?? 0, location = map.location
        let isIndoors = !isUnderSky
        snow?.isPaused = isIndoors
        snow?.walls.follow(harry, in: room, of: location)
        let height = missingGround
        snow?.advance(
            seconds: seconds * (visit?.pace ?? 1), weather: weather, camera: camera, wind: wind
        ) {
            collision.ground($0) ?? height
        }
    }

    // Main gameplay updates the road camera before player control and
    // NPCs. Both the view and this tick's spatial cues use that snapshot.
    private mutating func advanceCombat(
        raw: Int, dt: Float, controls: Set<Control>, stick: PlayerStick, running: Bool
    ) {
        if advanceMothFall(raw: raw, dt: dt) || advanceCarousel(raw: raw, dt: dt) || advanceLastFight(raw: raw) {
            return
        }

        let turn = (player.yaw - (previousStep?.player.yaw ?? player.yaw)).wrapped / dt
        guard let subject = encounter?.scene.cameraSubject(player, turnRate: turn, elapsed: raw) else { return }
        let oldView = roadCamera.pose
        let farView = looksAhead(controls)
        aimCarousel(looksAhead: farView, isNew: false, seconds: dt)
        aimAtLastBoss(looksAhead: farView)
        let pace = trailPace(brisk: farView || encounter?.scene.hasTarget == true)
        let cut = roadCamera.update(
            trail.follow(withHead(subject, farView: farView), pace: pace, seconds: dt), seconds: dt, farView: farView,
            mode: farViewMode, lens: lens)
        hasCameraCut = hasCameraCut || cut
        // The camera of the merry-go-round gets a new place on every update, but never leaps.
        previousStep = (player, cut && carousel == nil ? roadCamera.pose : oldView)
        if lens.shade > 0 { lens.advance(active: false, seconds: Double(dt)) }
        let heading = heading(controls: controls, stick: stick, running: running, seconds: dt)
        let step = combatStep(raw: raw)
        if cybil == nil { _ = carousel?.ride.advance(step, drive: .stops, harrySpeed: 0) }
        fight(step, controls: controls, stick: stick, heading: heading, running: running)
        followLastBoss(step)
        recenterLook(after: subject, from: oldView, seconds: dt)
        tickMusic(isDead: encounter?.scene.injury.dead == true)
        if screen.isClear { hasMenuMusic = false }
        openMenu()
    }

    /// One step of the encounter with Harry in control, heard from where the camera is before it.
    private mutating func fight(
        _ step: CombatStep, controls: Set<Control>, stick: PlayerStick, heading: MoveHeading?, running: Bool
    ) {
        let ear = eye
        collision.gatherCeilings(around: ceilingCenter)
        player.levelFloorQ12 = visit?.levelFloor(in: map.location.name)
        encounter?.scene.tickHarry(
            step, player: &player, controls: stick.steer(controls), stick: stick,
            heading: heading, running: running, collision: collision, camera: ear, assist: assist,
            demoSeed: demo?.seed)
        if !isPractice { admitEnemies() }
        encounter?.scene.tickOthers(step, player: player, collision: collision)
        if let voice = encounter?.scene.voiceCommand { speak(command: voice) }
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
        voiceCommand = nil
        alleyCue = nil
        doorCue = nil
        lighterCue = nil
        darknessCue = nil
        stopsVoice = false
        sceneSounds = lateSounds
        lateSounds = []
        settingsRequests = []
        savedCard = nil
        encounter?.scene.clearSounds()
        playDoor(closingDoor)
        closingDoor = nil
        readDirections(stick.steer(controls))
        menuInput.point(controls, stick: stick)
        guard seconds.isFinite, seconds > 0 else { return }
        let delta = clock.advance(seconds)
        if !isFrozen { sceneTime += delta }
        let dt = Float(clock.step)
        if nextLocation != nil || loadedGame != nil { return }
        if controlling {
            if demo != nil {
                advanceDemo(seconds: delta)
            } else {
                let locked = inCutscene
                for _ in 0..<clock.steps(for: delta) {
                    tick(
                        raw: eventClock.tick(), dt: dt, controls: controls, stick: stick, running: running,
                        locked: locked)
                }
            }
            if !isStaged { camera = eye }
        } else {
            moveFreeCamera(delta: delta, controls: stick.steer(controls), strength: stick.strength)
        }
        updateSnow(seconds: delta)
    }

    /// - Parameters:
    ///   - raw: The length of the tick in Q12 seconds.
    ///   - dt: The same in seconds.
    ///   - locked: Whether a scene had the controls before this display update.
    mutating func tick(
        raw: Int, dt: Float, controls: Set<Control>, stick: PlayerStick, running: Bool, locked: Bool
    ) {
        defer {
            advanceVoices(raw: raw)
            screen.advance(raw: raw)
            whiteScreen.advance(raw: raw)
            shake(raw: raw)
            masterVolume.advance(raw: raw, isMuted: isPaused)
        }
        countTime(raw: raw)
        if menu != nil {
            advanceMenu(raw: raw)
            return
        }
        if staffRoll != nil {
            advanceStaffRoll(raw: raw)
            return
        }

        let running = running != activeOptions.reversesRun
        let isShort = hidesWorld
        if demo == nil { visit?.tick(hidesWorld: isShort) } else { visit?.tick(length: raw) }
        visit?.holdsViewButton = controls.contains(.farView)
        updateAlley(raw: raw)
        pit?.update(raw: raw)
        if isPractice {
            advanceCombat(raw: raw, dt: dt, controls: controls, stick: stick, running: running)
            return
        }

        advanceStory(raw: raw, dt: dt, controls: controls, stick: stick, running: running, locked: locked)
        updateCafe(raw: raw)
        updateEnemies(raw: raw)
        countFight()
        updateVisit()
        if visit != nil { updateRain(raw: isFrozen || hidesWorld ? 0 : paced(raw)) }
    }

    /// Harry's native X and Z before he moves, Q12.
    private var ceilingCenter: SIMD2<Int> {
        [GroanerMovement.q(player.position.x), GroanerMovement.q(-player.position.z)]
    }

    /// A demo has recorded the length of each update. Everything else is on the clock of the encounter.
    mutating func combatStep(raw: Int) -> CombatStep { demo?.step ?? combatClock.next(raw: raw) }

    /// Event selection reads the previous pose. A movie or a scripted camera
    /// can own the entire tick, including the frame that releases control.
    private mutating func advanceStory(
        raw: Int, dt: Float, controls: Set<Control>, stick: PlayerStick, running: Bool, locked: Bool
    ) {
        if let gameOver {
            advance(gameOver, raw: raw)
            return
        }

        // vwGetViewPosition still observes the last committed pose
        // when Map_WorldObjectsUpdate runs, including callback exits.
        let lastEye = spottedCheryl && !events.flags.contains(6) ? eye : roadCamera.pose
        let before = player
        let scripted =
            events.beginTick(
                at: player.groundPosition, yaw: player.yaw, playerBusy: encounter?.scene.isBusy == true,
                worldLit: isLit) != nil
        assert(scripted == (script != nil))
        if !holdsFrames { tickMusic(isDead: encounter?.scene.injury.dead == true) }
        let farView = !locked && !inCutscene && lens.shade == 0 && looksAhead(controls)
        let pace = darknessPace, moved = isScripted
        if isFrozen {
            advanceFrozen(raw: raw)
            return
        }

        // Among enemies the encounter plays his steps itself.
        if encounter == nil || script != nil { stepHarry(scripted: moved, eye: lastEye) }

        var effective = raw
        var cinematic = true
        switch script {
        case .opening(let shot):
            advanceOpening(shot, raw: raw, dt: dt)
            return
        case .movie(let ticks):
            if !isBlackForMovie { holdHarry(raw: raw) }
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
        case .nightmare(let scene):
            advanceNightmare(scene, raw: raw)
        case .collapse:
            cinematic = false
            silence()
            vibration.play(Vibration.Request(script: .clearAll))
            completeEvent()
        case .room(let change):
            advanceRoom(change, raw: raw)
            return
        case .map(let shade):
            advanceMap(shade, raw: raw)
            return
        case .talk(let scene):
            advanceTalk(scene, raw: raw)
            return
        case .item(let scene):
            cinematic = false
            advance(scene, raw: raw)
        case .paperMap(let scene):
            cinematic = false
            advance(scene, raw: raw)
        case .attack(let scene):
            advance(scene, raw: raw)
            return
        case .aftermath(let scene):
            advance(scene, raw: raw)
        case .remark(let scene):
            cinematic = false
            advance(scene, raw: raw)
        case .picture(let scene):
            cinematic = false
            advance(scene, raw: raw)
        case .foundMap(let scene):
            cinematic = false
            advance(scene, raw: raw)
        case .program(let scene):
            advance(scene, raw: raw)
            cinematic = framesProgram
        case .saving: break
        case nil:
            if !spottedCheryl { cheryl?.advance(raw: raw) }
            let controls = locked ? [] : controls, stick = locked ? .neutral : stick
            if encounter != nil {
                aimCarousel(looksAhead: farView, isNew: false, seconds: dt)
                aimAtLastBoss(looksAhead: farView)
                advanceEncounter(raw: raw, dt: dt, controls: controls, stick: stick, running: running)
            } else {
                movePlayer(dt, controls: controls, stick: stick, running: running)
            }
            // Event_Update tested the pre-movement pose. The callback
            // sees the actor left by the rest of the selection tick.
            prepareSelection()
            if screen.isClear { hasMenuMusic = false }
            openMenu()
        }

        if spottedCheryl {
            updatePursuit(raw: effective, eye: lastEye, scripted: moved)
            updateDarkness(raw: effective, pace: pace)
        }
        // The bars wait behind a picture of the disc.
        if picture == nil {
            lens.advance(active: scripted && cinematic, seconds: tickLength, effective: effective)
        }
        followPlayer(from: before, scripted: scripted, farView: farView, dt: dt)
    }

    /// The original plays the movie and loads a room without running its frame loop.
    var holdsFrames: Bool {
        if staffRoll != nil { return true }

        return switch script {
        // Everything but Harry goes on until the picture is black for the movie.
        case .movie: isBlackForMovie
        case .room, .map: true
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
            in: map.location, at: player.groundPosition, random: &random)
        for step in steps {
            if step.isStumble { vibration.play(.stumble) }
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

    mutating func advanceMovie(_ ticks: Int) {
        guard isBlackForMovie else { return }

        if (ticks + 1) * StoryMedia.fps >= (movie?.frames.count ?? 0) * Self.hz {
            endMovie()
        } else {
            script = .movie(ticks: ticks + 1)
        }
    }

    private mutating func endMovie() {
        // The next row can begin at once, and another movie makes the picture black again.
        if visit != nil && activeEvent?.staysBlack != true { screen.start(.reveals) }
        completeEvent()
    }

    private mutating func advanceSpotted(_ incoming: CherylScene, raw: Int) {
        var scene = incoming
        let done = scene.tick(
            raw: raw, seconds: clock.step, voices: voices.state, player: &player, collision: collision)
        cheryl = scene.cheryl
        if scene.stopsVoice { voices.stop() }
        if let cue = scene.voice { speak(cue: cue) }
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
        let confirm = takeConfirmation()
        let done = scene.tick(
            raw: raw, confirm: confirm, player: &player,
            child: &cheryl, events: &events, collision: collision)
        scene.command.map { roadCamera.apply($0) }
        if done { completeEvent() } else { script = .pursuit(scene) }
    }

    /// Two answers stand above each other. A press counts once, however long it lasts.
    mutating func readDirections(_ controls: Set<Control>) {
        let held = controls.intersection([.forward, .backward])
        if takesPresses {
            let pressed = held.subtracting(heldDirections)
            if pressed.contains(.forward) { presses.append(.up) }
            if pressed.contains(.backward) { presses.append(.down) }
        } else {
            presses = []
        }
        heldDirections = held
    }

    mutating func advanceMessage(_ incoming: MessageScene, raw: Int) {
        var scene = incoming
        let confirm = takeConfirmation()
        let done = scene.tick(raw: raw, confirm: confirm, isFrozen: isFrozen, player: &player, collision: collision)
        if done { completeEvent() } else { script = .message(scene) }
    }

    private mutating func advanceLighter(_ incoming: LighterScene, raw: Int, eye: CameraPose) {
        var scene = incoming
        let confirm = takeConfirmation()
        let done = scene.tick(
            raw: raw, confirm: confirm, isFramed: lens.shade == 1, player: &player, lighter: &lighter,
            events: &events, collision: collision)
        if scene.strikes {
            lighterCue = CombatMix(
                storySoundAt: player.position, trim: Self.lighterTrim, player: player.position, camera: eye)
        }
        guard done else {
            script = .lighter(scene)
            return
        }

        completeEvent()
        spawnChildren()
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
            // The door of any other map has sounded as the event began.
            if visit == nil { doorCue = .opens }
            previousStep = nil
        }

        if change.tick(raw: raw) {
            screen = .black
            screen.start(.reveals)
            enter(change)
            demo?.arrive()
        } else {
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
        case .loadCheryl: screen.start(.reveals)
        case .exit(let skipped):
            if skipped { player.resumeOpening(at: shot.key) }
            cheryl = OpeningCheryl(collision: collision)
            completeEvent()
            startFollowing(returningFromOpening: true)
            return
        case .none: break
        }
        if shot.holding {
            player.rest(dt, collision: collision)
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
        let subject =
            encounter?.scene.cameraSubject(player, turnRate: turnRate, elapsed: Int(dt * 4096))
            ?? CameraSubject(player, turnRate: turnRate)
        let oldView = roadCamera.pose
        let view = trail.follow(
            withHead(subject, farView: farView), pace: scripted ? .immediate : trailPace(brisk: farView), seconds: dt)
        let cut = roadCamera.update(view, seconds: dt, farView: farView, mode: farViewMode, lens: lens)
        hasCameraCut = hasCameraCut || cut && carousel == nil
        previousStep = (before, cut && carousel == nil ? roadCamera.pose : oldView)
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

/// A test that fails shows each value of its expectation with all of its parts. The map and the combat assets of a world
/// have so many that the test would run for minutes and take gigabytes.
extension World: CustomReflectable {
    package var customMirror: Mirror { Mirror(self, children: []) }
}
