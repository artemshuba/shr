import SH1Assets
import SHCore
import simd

/// What the functions of a map do with the world while they run from the disc: ``MapProgram``.
extension World {
    private typealias Command = SoundCommand

    // MARK: - The world of the map

    /// Map_WorldObjectsInit and the enemies of a room that Harry has come into.
    mutating func enterProgram() {
        var state = programState(raw: 0), requests = [ProgramRequest]()
        visit?.program.enter(&state) { request in
            requests.append(request)
            return 0
        }
        keep(state)
        requests.forEach { perform($0) }
    }

    /// Map_WorldObjectsUpdate
    mutating func updateProgram(raw: Int) {
        var state = programState(raw: raw), requests = [ProgramRequest]()
        if isFrozen { state.worldTime = 0 }
        visit?.program.updateWorld(&state) { request in
            requests.append(request)
            return 0
        }
        keep(state)
        requests.forEach { perform($0) }
    }

    // MARK: - Scenes

    mutating func beginProgram(row: Int, slot: Int) {
        visit?.program.begin(row: row)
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
            scene.advanceHarry(seconds: Double(raw) / 4096)
            holdHarry(raw: raw)
            scene.figure.map { player.hold($0.sample, blend: $0.blend) }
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

        var state = programState(raw: raw)
        state.keys = Set(keys.map(\.programKey))
        let before = state, listener = (player: player.position, camera: eye)
        let context = ProgramScene.Context(
            story: story, raw: raw, keys: keys, items: state.situation.items,
            harry: harryOnPaperMaps,
            marks: { [events, map] page, flag in
                (map.menus?.paperMaps.marks(on: page) ?? []).filter { mark in
                    if let flag { return mark.flag == flag }
                    return events.flags.contains(mark.flag)
                }
            },
            balance: { CombatMix(storySoundAt: $0, player: listener.player, camera: listener.camera).balance })
        scene.beginPicture()
        let isOver = visit?.program.runScene(slot: scene.slot, &state) { scene.answer($0, in: context) } ?? true

        scene.holdsTime = state.worldTime == 0
        scene.hidesWorld = state.isWorldHidden || scene.picture != nil
        scene.direct(visit?.program.harry, from: player.sample)
        keep(state)
        change(from: before, to: state, picture: scene.picture)
        scene.requests.forEach { perform($0) }
        directCamera(scene.requests)
        scene.text.sound.map { playInterface($0) }
        if scene.text.stopsVoice { stopVoice() }
        return isOver
    }

    // MARK: - What both share

    private func programState(raw: Int) -> ProgramState {
        var state = ProgramState(
            situation, enemies: visit?.enemies ?? [], height: player.position.y,
            yaw: GroanerMovement.units(player.yaw), health: encounter?.scene.condition.health ?? 100 << 12,
            elapsed: raw)
        state.isStanding = player.speed == 0
        state.floor = collision.material(at: player.groundPosition)
        state.fade = screen.programFade
        state.bars = lens.bars
        let enemies = (encounter?.scene.enemies ?? []).filter { !($0 is AbsentEnemy || $0 is Padlock) }
        state.healthAround = enemies.map(\.healthQ12)
        state.isHarryDirected = visit?.isHarryDirected ?? false
        return state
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
        screen.follow(new)
        if new.bars != old.bars { lens.jump(to: new.bars) }
        framesProgram = new.bars == .appear || new.bars == .shown
        hidesHarryInProgram = !new.isHarryVisible
    }

    private mutating func perform(_ request: ProgramRequest) {
        switch request {
        case .give(let item, let count): take(StoryItem(rawValue: item), count: count)
        case .use(let item): belongings.use(StoryItem(rawValue: item))
        case .showWeapon(let isShown): hidesWeapon = !isShown
        case .keepAutosave: keepAutosave()
        case .flashlight(let isOn): encounter?.scene.isFlashlightOn = isOn
        case .shake(let script, let strength):
            if let script = VibrationScript(rawValue: script) {
                vibration.play(Vibration.Request(script: script, strength: strength))
            }
        case .call, .sound, .plainSound, .adjustSound, .adjustPlacedSound, .stopSound, .step: play(request)
        // The rest belongs to the scene, the camera or the light of the map.
        default: break
        }
    }

    /// vcUserCamTarget and vcUserWatchTarget. A scene that gives only one of them keeps the other.
    private mutating func directCamera(_ requests: [ProgramRequest]) {
        var shot = visit?.shot ?? MapVisit.Shot(), hasChanged = false, cuts = false
        for request in requests {
            switch request {
            case .eye(let place, let cut):
                shot.eye = place
                (hasChanged, cuts) = (true, cuts || cut)
            case .target(let place, let limits, let cut):
                shot.target = place
                shot.panLimit = limits.y
                (hasChanged, cuts) = (true, cuts || cut)
            case .releaseCamera(let cut):
                shot = MapVisit.Shot()
                hasChanged = false
                roadCamera.apply(.release(cuts: cut))
            default: break
            }
        }
        visit?.shot = shot
        guard hasChanged, let eye = shot.eye, let target = shot.target else { return }

        roadCamera.apply(.slowShot(eye: eye, target: target, cuts: cuts, panLimit: shot.panLimit))
        // The camera cuts even while the world stands still.
        if cuts && isFrozen {
            roadCamera.update(CameraSubject(player), seconds: 0, lens: lens)
            camera = roadCamera.pose
        }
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
        case .step(let id, let volume, let pitch):
            let cue = StorySounds.Cue(rawValue: id)
            sceneSounds.append(
                StorySound(cue: cue, mix: placed(cue, at: player, volume: volume, pitch: pitch, fades: true)))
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
    private mutating func call(_ number: Int) {
        switch SoundCommand(number) {
        case .voice: voiceCommand = number
        case .stopVoice: stopVoice()
        case .sound(let cue): playDoor(cue)
        case .stopSound(let cue): stop(cue)
        case .stopMusic: storyMusic?.fadeOut()
        case .song(let song): storyMusic?.swap(to: song)
        case nil: break
        }
    }

    private mutating func stop(_ cue: StorySounds.Cue) {
        sceneSounds.append(StorySound(cue: cue, mix: CombatMix(attenuation: 255), order: .stops))
    }

    private mutating func stopVoice() {
        voiceCommand = nil
        stopsVoice = true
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
