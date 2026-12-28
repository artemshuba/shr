import SH1Assets
import SHCore
import simd

/// The story of MAP0_S01 after Cybil has left.
extension World {
    /// Q8, D_800E23A1 as the radio comes on.
    private static let radioVolume = 224
    /// Sd_SfxPlay for a menu, 64 of 127.
    private static let interfaceAttenuation = 127
    /// Where the bird waits once it has passed the window, on the axes of the disc in Q12.
    private static let birdPerch = SIMD3(0, -10 * 4096, 280 * 4096)
    /// WorldMap: the sectors are this wide. The drinks belong to the one of the café.
    private static let sectorSize: Float = 40, cafeSector = SIMD2<Float>(0, -7)

    // MARK: - For the picture

    /// What the map shows, hides or changes.
    package var parts: Set<MapProp.Kind> {
        guard map.location != .carousel else { return carouselParts }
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
        switch script {
        case .item(let scene): scene.closeUp
        case .program(let scene): scene.closeUp
        default: nil
        }
    }
    /// Whether the paper map has the screen.
    package var showsPaperMap: Bool {
        if case let .paperMap(scene) = script { return scene.showsMap }
        return false
    }
    /// The question that is on the screen.
    var question: PromptReader? {
        switch script {
        case let .item(scene) where scene.isAsking: scene.reader
        case let .paperMap(scene) where scene.isAsking: scene.reader
        case let .foundMap(scene) where scene.isAsking: scene.reader
        case let .program(scene): scene.text.question
        default: nil
        }
    }
    /// The color of every character of ``subtitle``. Empty for text that is all white.
    package var subtitleColors: [TextColor] { question?.prompt.colors ?? page?.colors ?? [] }
    package var choice: StoryChoice? {
        isWorldHidden ? nil : question.flatMap { StoryChoice($0, usual: map.answers) }
    }
    package var shards: [GlassShard] { gameOver == nil ? cafe?.shards.shown ?? [] : [] }
    package var gameOverPicture: GameOverPicture? { gameOver?.picture }
    /// The two loops of the radio, and nothing while it is off.
    package var radio: [StorySound] {
        guard gameOver?.hasSilenced != true, !isWorldHidden else { return [] }
        if let visit { return visit.radio.sounds(heardFrom: camera) }
        guard let cafe, events.flags.contains(CafeFlag.radioNoise) else { return [] }

        return cafe.radio(player: player.position, camera: camera)
    }
    /// The camera holds the window until Harry walks away or the bird has passed.
    var windowShot: SceneTrack.Shot? {
        cafe?.watchesWindow == true ? map.cafe?.attack.shot(at: 0) : nil
    }

    // MARK: - Rules

    /// Whether presses answer a question or hurry the end of the game.
    package var takesPresses: Bool {
        if gameOver != nil || staffRoll != nil { return true }
        switch script {
        case .item, .paperMap, .foundMap, .program: return true
        default: return false
        }
    }

    /// Whether Harry has something to fight with.
    package var canFight: Bool { encounter?.scene.carried.isEmpty == false }

    // MARK: - Results

    /// What Harry has done with this tick counts for the results of the game.
    mutating func countFight() {
        playthrough.way.add(player.way)
        player.way = WalkedWay()
        if let count = encounter?.scene.takeCount() { playthrough.fights.add(count) }
    }

    // MARK: - Saves

    /// An autosave is on no list, so it needs no name.
    static let unnamedPlace = 0

    func saveStory(at position: SIMD2<Float>, facing yaw: Float, hasDoorCamera: Bool = false) -> StorySave {
        var save = StorySave(
            flags: events.flags, position: position, yaw: yaw, hasDoorCamera: hasDoorCamera,
            belongings: belongings, condition: encounter?.scene.condition ?? StoryCondition())
        save.random = sharedRandom
        save.saveCount = saveCount
        save.playTime = playTime
        save.playthrough = playthrough
        save.livingEnemies = arrival?.livingEnemies ?? [:]
        if let visit { save.livingEnemies = Dictionary(uniqueKeysWithValues: zip(MapName.all, visit.enemies)) }
        return save
    }

    /// SysState_SaveMenu_Update, for the saves that the game keeps without a word.
    mutating func keepAutosave() {
        let story = saveStory(at: player.groundPosition, facing: player.yaw)
        autosave = SaveRecord(story, in: map.location.name, at: Self.unnamedPlace)
    }

    /// Whether Harry has not woken up in the café yet. Where he comes from makes no difference to the movie before.
    func beginsCafe(with save: StorySave) -> Bool {
        map.cafe != nil && !save.flags.contains(CafeFlag.moviePlayed)
    }

    /// What a map does as it loads with a save.
    mutating func resume(_ save: StorySave) {
        if let shared = save.random { random = shared }
        belongings = save.belongings
        saveCount = save.saveCount
        playTime = save.playTime
        playthrough = save.playthrough
        guard !beginsCafe(with: save) else { return }

        screen = .black
        screen.start(.reveals)
        guard encounter == nil else { return }

        meetEnemies(in: save.condition)
        let flags = events.flags
        guard cafe != nil, encounter != nil, flags.contains(CafeFlag.map), !flags.contains(CafeFlag.fightBegan) else {
            return
        }

        addBird(at: Self.birdPerch, yaw: 0)
        encounter?.scene.direct(AirScreamer.self) { $0.startGliding() }
    }

    /// From here on Harry can fight, and walks as he does in an encounter.
    mutating func meetEnemies(in condition: StoryCondition) {
        guard let combatAssets, encounter == nil else { return }

        encounter = Encounter(
            CombatScene(
                enemies: [], rig: CombatRig(combatAssets), light: .day, random: random, difficulty: difficulty,
                location: map.location, condition: condition, beam: playthrough.beam))
        followOptions()
    }

    /// Cybil's pistol. He has it in his pocket, with nothing but what is in it.
    mutating func armHarry() {
        var condition = StoryCondition()
        condition.weapons = [.handgun]
        condition.ammunition = CombatAmmunition(
            unlimited: false, inventory: [.handgun: CombatAmmunition.Count(loaded: Belongings.pistolRounds, reserve: 0)]
        )
        meetEnemies(in: condition)
        count(.handgun)
    }

    // MARK: - Things

    mutating func ask(_ prompt: CafeTrack.Prompt, for item: StoryItem, flag: Int) {
        script = map.cafe?.prompts[prompt].map { .item(ItemTakeScene(item, prompt: $0, flag: flag)) }
    }

    /// A sound of the interface has no place in the world.
    ///
    /// - Parameter balance: From -64 on the left to 64 on the right.
    mutating func playInterface(_ cue: StorySounds.Cue, balance: Int = 0) {
        let mix = CombatMix(attenuation: Self.interfaceAttenuation, balance: balance, trim: trim(of: cue))
        sceneSounds.append(StorySound(cue: cue, mix: mix))
    }

    mutating func takePresses() -> [PromptReader.Key] {
        defer { presses = [] }
        return presses
    }

    /// The presses for a text. The button that skips counts as long as it is down.
    mutating func takeTextPresses() -> [PromptReader.Key] { withSkipButton(takePresses()) }

    func withSkipButton(_ presses: [PromptReader.Key]) -> [PromptReader.Key] {
        skipButton.isDown && !presses.contains(.skip) ? presses + [.skip] : presses
    }

    mutating func holdHarry(raw: Int) {
        guard !isFrozen else { return }

        player.rest(Float(raw) / 4096, collision: collision)
    }

    mutating func advance(_ incoming: ItemTakeScene, raw: Int) {
        var scene = incoming
        holdHarry(raw: raw)
        let step = scene.tick(raw: raw, keys: takeTextPresses())
        step.sound.map { playInterface($0) }
        if scene.hidesThing { events.setFlag(scene.flag) } else { events.clearFlag(scene.flag) }
        guard let outcome = step.outcome else {
            script = .item(scene)
            return
        }

        if outcome == .taken {
            take(scene.item, count: scene.count)
            // MapEvent_FlashlightItemTake: Harry has to switch it on.
            if scene.item == .flashlight { encounter?.scene.isFlashlightOn = false }
        }
        completeEvent()
    }

    mutating func advance(_ incoming: MapTakeScene, raw: Int) {
        var scene = incoming
        holdHarry(raw: raw)
        scene.tick(raw: raw, keys: takeTextPresses(), screen: screen)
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
        belongings.takeTownMap()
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

        let field = AirField(player, collision: collision, assets: combatAssets, difficulty: difficulty)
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
        if !isFrozen { cafe?.shards.advance(raw: raw, random: &random) }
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
        scene.tick(raw: raw, hasSong: storyMusic?.isChanging != true, voices: voices.state, player: &player)
        script = .attack(scene)
        camera = CameraPose(scene.shot)
        for noise in scene.noises { play(noise, heardFrom: ear) }
        apply(scene)
    }

    /// The host leaves the scene at once, with everything that it does.
    mutating func finish(_ incoming: AttackScene) {
        var scene = incoming, timer = EventClock(hz: Self.hz)
        for _ in 0..<(Self.hz * 120) where script != nil {
            scene.tick(raw: timer.tick(), hasSong: true, voices: nil, player: &player)
            apply(scene)
        }
        cutVoice()
    }

    private mutating func apply(_ scene: AttackScene) {
        if let bird = scene.bird { stageBird(bird) }
        for effect in scene.effects {
            switch effect {
            case .setFlag(let flag): events.setFlag(flag)
            case .startsRadio: cafe?.radioVolume = Self.radioVolume
            case .tunesRadio(let volume): cafe?.radioVolume = volume
            case .changesSong: storyMusic?.change(to: CafeMusic.fightSong)
            case .speak(let message): speak(cue: CafeTrack.voice(of: message))
            case .stopVoice: voices.stop()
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
        let isOver = scene.tick(raw: raw, voices: voices.state, player: &player, collision: collision)
        if scene.stopsVoice { voices.stop() }
        if let voice = scene.voice { speak(cue: CafeTrack.voice(of: voice)) }
        script = .aftermath(scene)
        guard isOver else { return }

        finishAftermath()
        completeEvent()
    }

    mutating func finishAftermath() {
        events.clearFlag(CafeFlag.radioNoise)
        events.setFlag(CafeFlag.aftermathPlayed)
    }

    // MARK: - Game over

    /// Whether the map lets Harry use the flashlight, or is dark.
    private var usesFlashlight: Bool {
        guard let lights = visit?.lights else { return cafe != nil }

        return lights.on.allowsFlashlight || lights.on.environment.isDark
    }

    mutating func beginGameOver() {
        gameOver = GameOverScene(
            seen: &seenTips, usesFlashlight: usesFlashlight, hasTip: difficulty != .hard, random: &random)
        presses = []
    }

    mutating func advance(_ incoming: GameOverScene, raw: Int) {
        var scene = incoming
        previousStep = (player, roadCamera.pose)
        let isPressed = takePresses().contains { $0 == .accept || $0 == .decline }
        if scene.picture == nil {
            tickMusic(isDead: true)
        } else {
            storyMusic = nil
        }
        scene.tick(raw: raw, isPressed: isPressed, screen: screen)
        gameOver = scene
        for effect in scene.effects {
            switch effect {
            case .fade(let fade, let speed): screen.start(fade, speed: speed)
            case .ends:
                autosave?.countReturn()
                end = .death
            }
        }
    }
}
