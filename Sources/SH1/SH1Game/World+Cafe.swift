import SH1Assets
import SHCore
import simd

/// The story of MAP0_S01 after Cybil has left.
extension World {
    /// The song of the fight among those of the map.
    private static let fightSong = 1
    /// Q8, D_800E23A1 as the radio comes on.
    private static let radioVolume = 224
    /// Sd_SfxPlay for a menu, 64 of 127.
    private static let interfaceAttenuation = 127
    /// Where the bird waits once it has passed the window, on the axes of the disc in Q12.
    private static let birdPerch = SIMD3(0, -10 * 4096, 280 * 4096)
    /// WorldMap: the sectors are this wide. The drinks belong to the one of the café.
    private static let sectorSize: Float = 40, cafeSector = SIMD2<Float>(0, -7)

    // MARK: - For the picture

    /// What the café shows, hides or changes.
    package var parts: Set<MapProp.Kind> {
        guard cafe != nil else { return [] }

        let flags = events.flags
        var parts: Set<MapProp.Kind> = [
            flags.contains(CafeFlag.fightBegan)
                ? .brokenWindow
                : flags.contains(CafeFlag.attackStarted) && !flags.contains(CafeFlag.windowBroke)
                    ? .windowOutside : .window
        ]
        if !flags.contains(CafeFlag.knife) { parts.insert(.knife) }
        if !flags.contains(CafeFlag.flashlight) { parts.insert(.flashlight) }
        if !flags.contains(CafeFlag.map) { parts.insert(.map) }
        if !flags.contains(CafeFlag.radio) { parts.insert(.radio) }
        guard (player.groundPosition / Self.sectorSize).rounded(.down) == Self.cafeSector else { return parts }

        if !flags.contains(CafeFlag.nearDrink) { parts.insert(.nearDrink) }
        if !flags.contains(CafeFlag.farDrink) { parts.insert(.farDrink) }
        return parts
    }
    /// The thing that Harry may take, in front of the camera.
    package var closeUp: ItemCloseUp? {
        if case let .item(scene) = script { return scene.closeUp }
        return nil
    }
    /// Whether the paper map has the screen.
    package var showsPaperMap: Bool {
        if case let .paperMap(scene) = script { return scene.showsMap }
        return false
    }
    /// The question that is on the screen.
    private var question: PromptReader? {
        switch script {
        case let .item(scene) where scene.isAsking: scene.reader
        case let .paperMap(scene) where scene.isAsking: scene.reader
        default: nil
        }
    }
    /// The color of every character of ``subtitle``. Empty for text that is all white.
    package var subtitleColors: [TextColor] { question?.prompt.colors ?? [] }
    package var choice: StoryChoice? {
        guard let question, let color = question.choiceColor, let answers = map.cafe?.answers else { return nil }

        return StoryChoice(answers: answers, selection: question.selection.rawValue, color: color)
    }
    package var shards: [GlassShard] { gameOver == nil ? cafe?.shards.shown ?? [] : [] }
    package var gameOverPicture: GameOverPicture? { gameOver?.picture }
    /// The two loops of the radio while it is on.
    package var radioMix: CombatMix? {
        guard let cafe, events.flags.contains(CafeFlag.radioNoise), gameOver?.hasSilenced != true else { return nil }

        return cafe.radioMix(player: player.position, camera: camera)
    }
    /// The camera holds the window until Harry walks away or the bird has passed.
    var windowShot: SceneTrack.Shot? {
        cafe?.watchesWindow == true ? map.cafe?.attack.shot(at: 0) : nil
    }

    // MARK: - Rules

    /// Whether presses answer a question or hurry the end of the game.
    package var takesPresses: Bool {
        if gameOver != nil { return true }
        switch script {
        case .item, .paperMap: return true
        default: return false
        }
    }

    /// Whether Harry has something to fight with.
    package var canFight: Bool { encounter?.scene.carried.isEmpty == false }

    private var isBirdAlive: Bool {
        encounter?.scene.enemies.contains { $0 is AirScreamer && $0.healthQ12 > 0 } == true
    }

    /// Text stops the world while an enemy lives. SysFlag_NoEventWorldFreeze keeps the bird of the scenes going.
    var isFrozen: Bool {
        guard cafe != nil, events.flags.contains(CafeFlag.fightBegan), isBirdAlive else { return false }

        switch script {
        case .message, .item, .paperMap: return true
        default: return false
        }
    }

    // MARK: - Saves

    func saveStory(at position: SIMD2<Float>, facing yaw: Float, hasDoorCamera: Bool = false) -> StorySave {
        StorySave(
            flags: events.flags, position: position, yaw: yaw, hasDoorCamera: hasDoorCamera,
            belongings: cafe?.belongings ?? Belongings(),
            condition: encounter?.scene.condition ?? StoryCondition())
    }

    /// What a map does as it loads with a save.
    mutating func resume(_ save: StorySave) {
        cafe?.belongings = save.belongings
        screen = .black
        screen.start(.reveals)
        guard let combatAssets, encounter == nil else { return }

        encounter = Encounter(
            CombatScene(
                enemies: [], rig: CombatRig(combatAssets), light: .day, random: random, difficulty: .normal,
                location: map.location, condition: save.condition))
        let flags = events.flags
        guard cafe != nil, flags.contains(CafeFlag.map), !flags.contains(CafeFlag.fightBegan) else { return }

        addBird(at: Self.birdPerch, yaw: 0)
        encounter?.scene.direct(AirScreamer.self) { $0.startGliding() }
    }

    /// Cybil's pistol. He has it in his pocket, with nothing but what is in it.
    mutating func armHarry() {
        guard let combatAssets, encounter == nil else { return }

        var condition = StoryCondition()
        condition.weapons = [.handgun]
        condition.ammunition = CombatAmmunition(
            unlimited: false, inventory: [.handgun: CombatAmmunition.Count(loaded: Belongings.pistolRounds, reserve: 0)]
        )
        encounter = Encounter(
            CombatScene(
                enemies: [], rig: CombatRig(combatAssets), light: .day, random: random, difficulty: .normal,
                location: map.location, condition: condition))
    }

    // MARK: - Things

    mutating func ask(_ prompt: CafeTrack.Prompt, for item: StoryItem, flag: Int) {
        script = map.cafe?.prompts[prompt].map { .item(ItemTakeScene(item, prompt: $0, flag: flag)) }
    }

    /// A sound of the interface has no place in the world.
    mutating func playInterface(_ cue: StorySounds.Cue) {
        sceneSounds.append(
            StorySound(cue: cue, mix: CombatMix(attenuation: Self.interfaceAttenuation, trim: cue.trim)))
    }

    /// Says no to a question.
    package mutating func decline() {
        if takesPresses { presses.append(.decline) }
    }

    private mutating func takePresses() -> [PromptReader.Key] {
        defer { presses = [] }
        return presses
    }

    private mutating func holdHarry(raw: Int) {
        guard !isFrozen else { return }

        player.update(Float(raw) / 4096, controls: [], running: false, collision: collision)
    }

    mutating func advance(_ incoming: ItemTakeScene, raw: Int) {
        var scene = incoming
        holdHarry(raw: raw)
        let step = scene.tick(raw: raw, keys: takePresses())
        step.sound.map { playInterface($0) }
        if scene.hidesThing { events.setFlag(scene.flag) } else { events.clearFlag(scene.flag) }
        guard let outcome = step.outcome else {
            script = .item(scene)
            return
        }

        if outcome == .taken {
            cafe?.belongings.take(scene.item)
            if scene.item == .knife { encounter?.scene.carry(.knife) }
        }
        completeEvent()
    }

    mutating func advance(_ incoming: MapTakeScene, raw: Int) {
        var scene = incoming
        holdHarry(raw: raw)
        scene.tick(raw: raw, keys: takePresses(), screen: screen)
        script = .paperMap(scene)
        scene.sound.map { playInterface($0) }
        for effect in scene.effects {
            switch effect {
            case .fade(let fade): screen.start(fade)
            case .showWindow: showWindow()
            case .leave: completeEvent()
            }
        }
    }

    /// Harry looks out of the window behind the counter, and the bird waits above the street.
    private mutating func showWindow() {
        guard let track = map.cafe?.attack else { return }

        events.setFlag(CafeFlag.map)
        cafe?.belongings.hasTownMap = true
        player.place(at: CafeStory.mapPlace, facing: CafeStory.mapYaw, collision: collision)
        guard let bird = track.place(of: "BIRD", at: 0), encounter != nil else { return }

        cafe?.watchWindow()
        let shot = track.shot(at: 0)
        roadCamera.apply(.shot(eye: shot.eye, target: shot.target, cuts: true))
        addBird(at: CombatSpace.native(bird.position), yaw: GroanerMovement.units(bird.yaw))
        stageBird(bird)
    }

    // MARK: - Air Screamer

    private mutating func addBird(at point: SIMD3<Int>, yaw: Int) {
        guard let combatAssets else { return }

        let field = AirField(player, collision: collision, assets: combatAssets, difficulty: .normal)
        encounter?.scene.add(
            AirScreamer(cafeAt: point, yaw: yaw, field: field, assets: combatAssets, random: &random))
    }

    private mutating func stageBird(_ place: SceneTrack.Place) {
        encounter?.scene.direct(AirScreamer.self) {
            $0.stage(
                at: CombatSpace.native(place.position), yaw: GroanerMovement.units(place.yaw),
                pitch: GroanerMovement.units(place.pitch))
        }
    }

    /// Map_WorldObjectsUpdate, after the event of the tick.
    mutating func updateCafe(raw: Int) {
        guard cafe != nil, gameOver == nil, !holdsFrames, nextLocation == nil else { return }

        let flags = events.flags
        if flags.contains(CafeFlag.knife) && flags.contains(CafeFlag.map) {
            events.setFlag(CafeFlag.hasKnifeAndMap)
        } else {
            events.clearFlag(CafeFlag.hasKnifeAndMap)
        }
        if flags.contains(CafeFlag.map) && !flags.contains(CafeFlag.flyByEnded) { updateFlight(raw: raw) }
        if flags.contains(CafeFlag.fightBegan) && !flags.contains(CafeFlag.birdDied),
            let bird = encounter?.scene.enemies.first(where: { $0 is AirScreamer }), bird.healthQ12 < 0
        {
            events.setFlag(CafeFlag.birdDied)
            events.clearFlag(CafeFlag.talkEnded)
            events.clearFlag(CafeFlag.fights)
        }
        guard !isFrozen else { return }

        cafe?.shards.advance(raw: raw, random: &random)
        guard script != nil, encounter != nil else { return }

        // The encounter runs by itself while Harry is free.
        encounter?.scene.tickEnemies(combatClock.next(raw: raw), player: player, collision: collision, camera: camera)
    }

    /// The bird passes the window.
    private mutating func updateFlight(raw: Int) {
        guard let bird = encounter?.scene.enemies.lazy.compactMap({ $0 as? AirScreamer }).first,
            let track = map.cafe?.attack
        else { return }

        let rate = bird.clock.rate(AirPlayback.Driver(control: .freeFlight))
        let cue = cafe?.advanceFlight(
            raw: raw, rate: rate, player: player, hasStarted: events.flags.contains(CafeFlag.flyByStarted))
        switch cue {
        case .starts:
            events.setFlag(CafeFlag.flyByStarted)
            encounter?.scene.direct(AirScreamer.self) { $0.continueFlight() }
        case .ends:
            events.setFlag(CafeFlag.flyByEnded)
            cafe?.leaveWindow()
            roadCamera.apply(.release(cuts: true))
            let point = SIMD3(bird.positionQ12.x, Self.birdPerch.y, Self.birdPerch.z)
            encounter?.scene.direct(AirScreamer.self) {
                $0.stage(at: point, yaw: $0.yaw, pitch: $0.movement.pitch)
            }
        case .some(.none), nil:
            guard events.flags.contains(CafeFlag.flyByStarted), let time = cafe?.flightTime else { return }

            track.place(of: "BIRD", at: time).map { stageBird($0) }
        }
    }

    // MARK: - Attack

    mutating func advance(_ incoming: AttackScene, raw: Int) {
        var scene = incoming
        let ear = camera
        // The original has no way to skip it.
        skipRequested = false
        scene.tick(raw: raw, hasSong: storyMusic?.isChanging != true, player: &player)
        script = .attack(scene)
        camera = CameraPose(scene.shot)
        for noise in scene.noises { play(noise, heardFrom: ear) }
        apply(scene)
    }

    /// The host leaves the scene at once, with everything that it does.
    mutating func finish(_ incoming: AttackScene) {
        var scene = incoming, timer = EventClock(hz: Self.hz)
        for _ in 0..<(Self.hz * 120) where script != nil {
            scene.tick(raw: timer.tick(), hasSong: true, player: &player)
            apply(scene)
        }
        voiceCue = nil
    }

    private mutating func apply(_ scene: AttackScene) {
        if let bird = scene.bird { stageBird(bird) }
        for effect in scene.effects {
            switch effect {
            case .setFlag(let flag): events.setFlag(flag)
            case .startsRadio: cafe?.radioVolume = Self.radioVolume
            case .tunesRadio(let volume): cafe?.radioVolume = volume
            case .changesSong: storyMusic?.change(to: Self.fightSong)
            case .speak(let message): voiceCue = CafeTrack.voice(of: message)
            case .breaksGlass(let pane): cafe?.shards.smash(pane, random: &random)
            case .callsBird: encounter?.scene.direct(AirScreamer.self) { $0.continueFlight() }
            case .leave: beginFight()
            }
        }
    }

    /// Player_ControlUnfreeze(false) and Player_FallBackward.
    private mutating func beginFight() {
        encounter?.scene.direct(AirScreamer.self) { $0.startFight() }
        completeEvent()
        startFollowing(returningFromOpening: true)
        encounter?.scene.throwDown(&player, collision: collision)
    }

    mutating func advance(_ incoming: AftermathScene, raw: Int) {
        var scene = incoming
        events.clearFlag(CafeFlag.radioNoise)
        let isOver = scene.tick(raw: raw, player: &player, collision: collision)
        if let voice = scene.voice { voiceCue = CafeTrack.voice(of: voice) }
        script = .aftermath(scene)
        guard isOver else { return }

        finishAftermath()
        completeEvent()
    }

    mutating func finishAftermath() {
        events.clearFlag(CafeFlag.radioNoise)
        events.setFlag(CafeFlag.aftermathPlayed)
    }

    // MARK: - Frozen world

    /// Only the text goes on.
    mutating func advanceFrozen(raw: Int) {
        previousStep = (player, roadCamera.pose)
        switch script {
        case .item(let scene): advance(scene, raw: raw)
        case .paperMap(let scene): advance(scene, raw: raw)
        case .message(let scene):
            let harry = player
            advanceMessage(scene, raw: raw)
            player = harry
        default: break
        }
    }

    // MARK: - Game over

    mutating func beginGameOver() {
        gameOver = GameOverScene(seen: &seenTips, usesFlashlight: cafe != nil, random: &random)
        presses = []
    }

    mutating func advance(_ incoming: GameOverScene, raw: Int) {
        var scene = incoming
        previousStep = (player, roadCamera.pose)
        let isPressed = takePresses().contains { $0 == .accept || $0 == .decline }
        if scene.picture == nil {
            storyMusic?.tick(flags: events.flags, isDead: true)
        } else {
            storyMusic = nil
        }
        scene.tick(raw: raw, isPressed: isPressed, screen: screen)
        gameOver = scene
        for effect in scene.effects {
            switch effect {
            case .fade(let fade, let speed): screen.start(fade, speed: speed)
            case .restarts:
                restart(from: autosave ?? arrival)
                hasRestored = true
            }
        }
    }
}
