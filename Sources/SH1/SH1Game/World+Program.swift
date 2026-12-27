import SH1Assets
import SHCore
import simd

/// What the functions of a map do with the world while they run from the disc: ``MapProgram``.
extension World {
    private typealias Command = SoundCommand

    // MARK: - The world of the map

    /// The enemies of a room that Harry has come into, and in a new map its objects too.
    mutating func enterProgram(isNewMap: Bool) {
        var state = programState(raw: 0), requests = [ProgramRequest]()
        let floor = programFloor
        visit?.program.enter(&state, isNewMap: isNewMap) { request in
            if case .floor(let place) = request { return floor(place).answer }

            requests.append(request)
            return 0
        }
        keep(state)
        requests.forEach { perform($0) }
        let arrivalShot = Self.arrivalShot(in: requests)
        visit?.arrivalShot = arrivalShot
    }

    /// Map_WorldObjectsUpdate, and func_44 behind the camera.
    mutating func updateProgram(raw: Int) {
        if raw > 0, !isFrozen { visit?.updateViewButton() }
        var state = programState(raw: raw), requests = [ProgramRequest]()
        state.worldTime = isFrozen ? 0 : paced(raw)
        let lampLevel = lampLevel, floor = programFloor
        visit?.program.updateWorld(&state) { request in
            switch request {
            case .lampLevel(let place): return lampLevel(place)
            case .floor(let place): return floor(place).answer
            default:
                requests.append(request)
                return 0
            }
        }
        keep(state)
        state.changedFadeSpeed.map { screen.changeSpeed(to: $0) }
        hasCameraCut = false
        // SHR has the sounds of the merry-go-round itself while it runs the fight there.
        if ridesCarousel { requests.removeAll(where: \.isSound) }
        // It aims the camera of that fight and of the last one as well.
        if carousel != nil || lastFight != nil { requests.removeAll(where: \.isCamera) }
        requests.forEach { perform($0) }
        directCamera(requests)
    }

    /// Those whom the functions of the map move.
    var programFigures: [StoryFigure] {
        guard let visit else { return [] }

        return visit.program.actors.compactMap { actor in
            guard actor.isVisible, let model = visit.story.actor(actor.character) else { return nil }

            return StoryFigure(actor, model: model)
        }
    }

    /// WeatherParticle_SystemUpdate does nothing while Harry looks at the light in the sky above the resort: function 7 of
    /// MAP5_S01, func_800EC42C, at its step 8.
    var isBlindToSnow: Bool {
        /// `g_MapEventParam` and `sysStateSteps[0]`.
        let light = (slot: 7, step: 8)
        guard map.location == .resort, case .program(let scene) = script else { return false }

        return scene.slot == light.slot && visit?.program.step == light.step
    }

    /// Where the cursor of a riddle is, in a picture of 320 by 240 with its origin in the middle.
    package var cursor: SIMD2<Int>? { if case .program(let scene) = script { scene.cursor } else { nil } }

    // MARK: - Scenes

    mutating func beginProgram(_ row: MapEvent, slot: Int) {
        visit?.program.begin(row: row.row, usedItem: row.activation == .item ? row.requiredItem : nil)
        script = .program(ProgramScene(slot: slot))
    }

    /// One simulation tick of a scene. The function itself runs once for each picture of the original.
    mutating func advance(_ incoming: ProgramScene, raw: Int) {
        var scene = incoming
        if let frame = visit?.frame, run(&scene, raw: frame, keys: takePresses()) {
            script = .program(scene)
            completeEvent()
            return
        }

        if !scene.holdsTime {
            let raw = paced(raw)
            scene.advanceHarry(seconds: Double(raw) / 4096)
            holdHarry(raw: raw)
            if let figure = scene.figure {
                // Player_ControlFreeze. A blow that he has just got would show its own pose.
                if encounter?.scene.reacting == true { encounter?.scene.raiseHarry() }
                player.hold(figure.sample, blend: figure.blend)
            }
        }
        script = .program(scene)
    }

    /// The host shortcut: a hasty player runs through the scene without its pictures and sounds.
    mutating func finish(_ incoming: ProgramScene) {
        /// Two minutes of the original.
        let limit = 3000, frame = 164
        var scene = incoming
        for index in 0..<limit {
            let isOver = run(&scene, raw: frame, keys: index.isMultiple(of: 2) ? [.accept] : [])
            script = .program(scene)
            screen = screen.finished
            if isOver { break }
        }
        sceneSounds = []
        voiceCommand = nil
        stopsVoice = true
        screen = .clear
    }

    /// - Returns: Whether Harry is free again.
    private mutating func run(_ scene: inout ProgramScene, raw: Int, keys: [PromptReader.Key]) -> Bool {
        guard let story = visit?.story else { return true }

        visit?.voiceTime -= Double(raw) / 4096
        var state = programState(raw: raw)
        state.keys = Set(keys.map(\.programKey))
        scene.pad.update(menuInput.ways)
        state.heldKeys = Set(scene.pad.held.compactMap(\.programKey))
        if skipButton.isDown { state.heldKeys.insert(.skip) }
        state.repeatedKeys = Set(scene.pad.pulsed.compactMap(\.programKey))
        let before = state, listener = (player: player.position, camera: eye)
        let context = ProgramScene.Context(
            story: story, raw: raw, keys: withSkipButton(keys), items: state.situation.items,
            harry: harryOnPaperMaps,
            marks: { [events, map] page, flag in
                (map.menus?.paperMaps.marks(on: page) ?? []).filter { mark in
                    if let flag { return mark.flag == flag }
                    return events.flags.contains(mark.flag)
                }
            },
            isSpeaking: (visit?.voiceTime ?? 0) > 0, song: storyMusic?.song,
            isMusicFading: storyMusic?.isFadingOut ?? false,
            balance: { CombatMix(storySoundAt: $0, player: listener.player, camera: listener.camera).balance },
            lampLevel: lampLevel, floor: programFloor)
        scene.beginPicture()
        let isOver = visit?.program.runScene(slot: scene.slot, &state) { scene.answer($0, in: context) } ?? true

        scene.holdsTime = state.worldTime == 0
        visit?.pace = Double(state.worldTime) / Double(raw)
        scene.hidesWorld = state.isWorldHidden || scene.picture != nil
        scene.direct(visit?.program.harry, from: player.sample)
        keep(state)
        change(from: before, to: state, picture: scene.picture)
        scene.requests.forEach { perform($0) }
        directCamera(scene.requests)
        showGlance(in: scene.requests)
        scene.text.sound.map { playInterface($0) }
        if scene.text.stopsVoice { stopVoice() }
        if let ending = state.ending { finishGame(ending) }
        if state.isGameOver { beginGameOver() }
        return isOver
    }

    // MARK: - What both share

    func programState(raw: Int) -> ProgramState {
        var state = ProgramState(
            situation, enemies: visit?.enemies ?? [], height: player.position.y,
            yaw: GroanerMovement.units(player.yaw), health: encounter?.scene.condition.health ?? 100 << 12,
            elapsed: raw)
        let floor = programFloor(player.groundPosition)
        state.lastFloor = floor.kind == 0 ? nil : floor.height
        state.isStanding = player.speed == 0
        state.hasFallenBackward = encounter?.scene.injury.lastWayDown == .backward
        state.fade = screen.programFade
        state.isFadeWhite = screen.isWhite
        state.bars = lens.bars
        let enemies = (encounter?.scene.enemies ?? []).filter { !($0 is AbsentEnemy || $0 is Padlock) }
        state.healthAround = enemies.map(\.healthQ12)
        state.rider = carouselRider
        state.isHarryDirected = visit?.isHarryDirected ?? false
        state.light = encounter?.scene.night?.environment
        state.view = ProgramView(eye)
        state.view.hasCut = hasCameraCut
        state.view.projection = Int((visit?.projection ?? lens.projection).rounded())
        state.viewButton = visit?.viewButton ?? ViewButton()
        state.viewButton.isReversed = activeOptions.reversesView
        state.viewButton.showsSelfView = activeOptions.usesSelfView
        state.seenEndings = saveCard.seenEndings
        writeLastBones(to: &state)
        state.actorBones = actorBones()
        if case .program = script {
            state.stick = menuInput.programStick
            state.bones = harryBones
        }
        return state
    }

    /// How much of the lamp gets to a place, in 1/128. The functions of a map ask while the world changes.
    private var lampLevel: (SIMD3<Float>) -> Int {
        { [encounter, player] in encounter?.scene.lampLevel(at: $0, player: player) ?? AcidRange.daylight }
    }

    /// Collision_SurfaceGet
    private var programFloor: (SIMD2<Float>) -> ProgramFloor {
        { [collision] place in
            let surface = collision.streetSurface([GroanerMovement.q(place.x), GroanerMovement.q(-place.y)])
            return ProgramFloor(height: surface.height, kind: surface.material, slope: surface.slope)
        }
    }

    /// Q12 seconds of the world in as many of the console: a scene can change `g_DeltaTime` for all who come after it.
    func paced(_ raw: Int) -> Int { Int((Double(raw) * (visit?.pace ?? 1)).rounded()) }

    /// The head and the right hand, `HarryBone_Head` and `HarryBone_RightHand`.
    private static let sceneBones = [HeadView.bone, 10]

    var harryBones: [Int: BonePlace] {
        guard let hero = combatAssets?.hero else { return [:] }

        return hero.bones(
            Self.sceneBones, sample: player.sample, from: player.previous, blend: player.blend, story: heroKeys,
            position: player.position, yaw: player.yaw)
    }

    /// The bones of those whom the scenes of the map have loaded, as the last picture has shown them.
    private func actorBones() -> [Int: [BonePlace]] {
        (visit?.program.loadedCharacters ?? []).reduce(into: [:]) { bones, character in
            bones[character] = lastFigure(character)?.bones
        }
    }

    /// A character that the map moves, as the last picture has shown it.
    func lastFigure(_ character: Int) -> StoryFigure? {
        guard let visit, let actor = visit.program.actors.first(where: { $0.character == character }) else {
            return nil
        }

        return visit.story.actor(character).map { StoryFigure(actor, model: $0) }
    }

    /// What outlives the picture.
    private mutating func keep(_ state: ProgramState) {
        events.replaceFlags(with: state.situation.flags)
        visit?.enemies = state.enemies
        visit?.bansEnemies = state.bansEnemies
        visit?.isHarryDirected = state.isHarryDirected
        visit?.lightShare = state.lightShare
    }

    private mutating func change(from old: ProgramState, to new: ProgramState, picture: StoryPicture?) {
        if new.situation.position != old.situation.position || new.yaw != old.yaw {
            let yaw = Float(new.yaw) * .pi / 2048
            player.place(at: new.situation.position, facing: yaw, collision: collision)
            previousStep = nil
        }
        player.lift(to: new.isHarryDirected ? new.height : nil, collision: collision)
        screen.follow(new)
        if new.bars != old.bars { lens.jump(to: new.bars) }
        framesProgram = new.bars == .appear || new.bars == .shown
        hidesHarryInProgram = !new.isHarryVisible
    }

    private mutating func perform(_ request: ProgramRequest) {
        switch request {
        case .give(let item, let count): take(StoryItem(rawValue: item), count: count)
        case .use(let item): belongings.use(StoryItem(rawValue: item))
        case .showWeapon(let isShown): hidesHeldThings = !isShown
        case .keepAutosave: keepAutosave()
        case .hold(let item): visit?.hold(item: item)
        case .projection(let distance): visit?.projection = Float(distance)
        case .flashlight(let isOn): encounter?.scene.isFlashlightOn = isOn
        case .shake(let script, let strength):
            if let script = VibrationScript(rawValue: script) {
                vibration.play(Vibration.Request(script: script, strength: strength))
            }
        case .flare(let isOn): visit?.hidesFlare = !isOn
        case .weather(let kind): startWeather(kind, in: visit?.room ?? 0)
        case .rainBegins: beginRain()
        case .heroKeys(let file):
            let keys = map.story?.heroKeys(file: file)
            visit?.heroKeys = keys
        case .song(let song): storyMusic?.swap(to: song)
        case .spill(let place, let isLiquid):
            encounter?.scene.affect { $0.effects.spill(at: place, isLiquid: isLiquid, random: &$0.random) }
        case .bleed(let place, let body, let size, let kind, let sprays):
            let collision = collision
            encounter?.scene.affect {
                $0.bleed(
                    at: place, size: size, owner: nil, blood: BloodSource(rawValue: kind), anchor: body,
                    sprays: sprays, on: collision)
            }
        case .dust, .dig, .stirFloor, .clearFloor: breakFloor(request)
        case .pool(let place, let size, let kind, let isGrown):
            encounter?.scene.affect {
                $0.effects.pour(at: place, size: size, kind: kind, isGrown: isGrown, random: &$0.random)
            }
        case .clearBlood: encounter?.scene.affect { $0.effects.clearBlood() }
        case .spawn(let spawn): bring(spawn)
        case .release(let row): release(row)
        case .restart(let spawn): restart(spawn)
        case .prepareCredits(let ending): visit?.ending = ending
        case .startCredits: playEndingSong()
        case .showCredits(let isWhite): showStaffRoll(isWhite: isWhite)
        case _ where request.isSound: play(request)
        // The rest belongs to the scene, the camera or the light of the map.
        default: break
        }
    }

    /// Chara_Spawn of an enemy that SHR moves.
    private mutating func bring(_ spawn: EnemySpawn) {
        guard StoryEnemyFactory.canMake(spawn), let slot = visit?.spawner.occupy(row: spawn.row) else { return }

        place(StorySpawner.Arrival(slot: slot, spawn: spawn))
    }

    /// The scene lets an enemy go that has waited in the wall, in the water or on the ceiling.
    private mutating func release(_ row: Int) {
        guard let slot = visit?.spawner.slot(of: row) else { return }

        encounter?.scene.direct(HangedScratcher.self, in: slot) { $0.entrance.isReleased = true }
    }

    /// The enemy of a row begins anew where the scene has put it.
    private mutating func restart(_ spawn: EnemySpawn) {
        guard StoryEnemyFactory.canMake(spawn), let slot = visit?.spawner.slot(of: spawn.row) else { return }

        place(StorySpawner.Arrival(slot: slot, spawn: spawn))
    }

    /// vcUserCamTarget and vcUserWatchTarget. Whoever gives only one of them keeps the other.
    private mutating func directCamera(_ requests: [ProgramRequest]) {
        var shot = (visit?.shot ?? SceneShot()).settled, hasChanged = false
        for request in requests {
            if case .releaseCamera(let cut) = request {
                shot = SceneShot(cutsEye: cut, cutsTarget: cut)
                hasChanged = false
                visit?.projection = nil
                roadCamera.apply(.release(cuts: cut))
            } else if shot.take(request) {
                hasChanged = true
            }
        }
        visit?.shot = shot
        guard hasChanged else { return }

        roadCamera.apply(.part(shot))
        if shot.cuts { cutWhileFrozen() }
    }

    /// Vc_SetLookAtMatFromBoneCoord counts for one picture, whatever else the scene tells the camera.
    private mutating func showGlance(in requests: [ProgramRequest]) {
        let glances = requests.compactMap { request -> CameraPose? in
            guard case .lookFromBone(let place, let axes) = request else { return nil }

            return CameraPose(position: place, angles: ViewAngles(rotation: simd_quatf(axes)))
        }
        if roadCamera.glance(from: glances.last) { cutWhileFrozen() }
    }

    /// The camera cuts even while the world stands still.
    private mutating func cutWhileFrozen() {
        guard isFrozen else { return }

        roadCamera.update(CameraSubject(player), seconds: 0, lens: lens)
        camera = roadCamera.pose
    }

    /// func_800D6C88 of MAP1_S06 has vcExecCamera show a shot while the map loads and gives the camera back at once.
    ///
    /// - Returns: Where the road camera sets out from. Nil for its usual place behind Harry.
    private static func arrivalShot(in requests: [ProgramRequest]) -> SceneShot? {
        var shot = SceneShot()
        requests.forEach { _ = shot.take($0) }
        return shot.isEmpty ? nil : shot
    }

    /// The arrow for Harry on the paper map of a number.
    private var harryOnPaperMaps: (Int) -> PaperMapPlace? {
        // A copy of the world would make the memory of the console a copy as well.
        let place = CombatSpace.native(player.position), heading = GroanerMovement.units(player.yaw)
        return { [map] page in
            guard let tables = map.menus?.paperMaps else { return nil }

            return PaperMapPlace(
                on: page, current: page, in: map.location.name, at: [place.x, place.z], heading: heading,
                tables: tables)
        }
    }

    // MARK: - Sounds

    private mutating func play(_ request: ProgramRequest) {
        let ear = eye, player = player.position
        func placed(
            _ cue: StorySounds.Cue, at place: SIMD3<Float>, volume: Int, pitch: Int?, fades: Bool
        ) -> CombatMix {
            CombatMix(
                source: place, volume: volume, pitch: pitch, trim: trim(of: cue), player: player, camera: ear,
                attenuate: fades)
        }

        switch request {
        case .call(let command): call(command)
        case .sound(let id, let place, let volume, let fades):
            let cue = StorySounds.Cue(rawValue: id)
            sceneSounds.append(
                StorySound(cue: cue, mix: placed(cue, at: place, volume: volume, pitch: nil, fades: fades)))
        case .step(let id, let place, let volume, let pitch):
            let cue = StorySounds.Cue(rawValue: id)
            sceneSounds.append(
                StorySound(cue: cue, mix: placed(cue, at: place, volume: volume, pitch: pitch, fades: true)))
        case .plainSound(let id, let balance, let attenuation):
            let cue = StorySounds.Cue(rawValue: id)
            let mix = CombatMix(attenuation: attenuation, balance: balance, trim: trim(of: cue))
            sceneSounds.append(StorySound(cue: cue, mix: mix))
        case .adjustSound(let id, let balance, let attenuation, let pitch):
            let cue = StorySounds.Cue(rawValue: id)
            let mix = CombatMix(
                attenuation: attenuation, balance: balance, trim: trim(of: cue), fine: CombatMix.fine(pitch))
            sceneSounds.append(StorySound(cue: cue, mix: mix, order: .changes))
        case .adjustPlacedSound(let id, let place, let volume, let range, let pitch):
            let cue = StorySounds.Cue(rawValue: id)
            let mix =
                range.isFinite
                ? CombatMix(
                    loopAt: place, volume: volume, range: range, trim: trim(of: cue), player: player, camera: ear)
                : placed(cue, at: place, volume: volume, pitch: pitch, fades: true)
            sceneSounds.append(StorySound(cue: cue, mix: mix, order: .changes))
        case .stopSound(let id): stop(StorySounds.Cue(rawValue: id))
        default: break
        }
    }

    /// SD_Call
    mutating func call(_ number: Int) {
        switch SoundCommand(number) {
        case .voice:
            voiceCommand = number
            let length = visit?.story.voiceLength(number) ?? 0
            visit?.voiceTime = length
        case .stopVoice: stopVoice()
        case .sound(let cue): playDoor(cue)
        case .stopSound(let cue): stop(cue)
        case .stopMusic: storyMusic?.fadeOut()
        case nil: break
        }
    }

    private mutating func stop(_ cue: StorySounds.Cue) {
        sceneSounds.append(StorySound(cue: cue, mix: CombatMix(attenuation: 255), order: .stops))
    }

    mutating func stopVoice() {
        voiceCommand = nil
        stopsVoice = true
        visit?.voiceTime = 0
    }
}

extension PromptReader.Key {
    fileprivate var programKey: ProgramState.Key {
        switch self {
        case .up: .up
        case .down: .down
        case .accept: .accept
        case .decline: .cancel
        case .skip: .skip
        }
    }
}

extension MenuButton {
    /// Nil for a button that no scene reads while it is down.
    fileprivate var programKey: ProgramState.Key? {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        default: nil
        }
    }
}
