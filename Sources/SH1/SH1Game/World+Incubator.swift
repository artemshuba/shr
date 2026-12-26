import SH1Assets
import SHCore
import simd

/// The fight with the Incubator in MAP7_S03, with the events that end it.
extension World {
    /// The camera of the button for the far view, func_800E14DC. Metres, native Y
    private enum View {
        /// The eye is this far in front of Harry and this far behind him, away from the boss.
        static let ahead: Float = 1.5, away: Float = 2.5, height: Float = 2.3
        /// It looks at a point this far in front of the boss.
        static let near: Float = 1, targetHeight: Float = 0.8
    }

    /// The event flags of the end.
    private enum Flag {
        /// The boss has no health left. It ends the song, and the scene waits for it.
        static let isBeaten = 582
        /// The scene has ended, and so have the two movies.
        static let hasEnded = 586, isOver = 587, hasShownFirst = 590, hasShownLast = 589
    }

    /// Q12. func_800E3D18 gives Harry his health back.
    private static let fullHealth = 409_600

    /// The movie that is on, or the one that comes first.
    package var movie: StoryMedia? { incubator?.movie == .last ? map.ending?.lastMovie : map.media }
    /// Tells two movies of a map apart.
    package var movieNumber: Int { (incubator?.movie ?? .first).rawValue }

    private var incubatorBoss: MonsterIncubator? {
        encounter?.scene.enemies.lazy.compactMap { $0 as? MonsterIncubator }.first
    }

    /// Looks over Harry at the boss while the player holds the button. The roads of the map have the camera otherwise.
    mutating func aimIncubator(looksAhead: Bool) {
        guard let incubator, !incubator.isInScene, let boss = incubatorBoss else { return }
        guard looksAhead else {
            roadCamera.apply(.release(cuts: false))
            return
        }

        let place = SIMD2(boss.position.x, boss.position.z), harry = SIMD2(player.position.x, player.position.z)
        let way = harry - place, distance = simd_length(way)
        let away = distance > 0 ? way / distance : [0, 1]
        let eye = harry + SIMD2(sin(player.yaw), -cos(player.yaw)) * View.ahead + away * View.away
        let target = place + away * View.near
        roadCamera.apply(
            .shot(eye: [eye.x, View.height, eye.y], target: [target.x, View.targetHeight, target.y], cuts: false))
    }

    /// What follows the boss after its own update. The light around it changes on the frames of the original,
    /// Map_WorldObjectsUpdate.
    mutating func followIncubator(_ step: CombatStep) {
        if incubatorBoss?.control.isBeaten == true, encounter?.scene.injury.dead == false {
            events.setFlag(Flag.isBeaten)
        }
        guard step.control > 0, var fight = incubator, let assets = combatAssets?.monsterIncubator else { return }

        if let boss = incubatorBoss { fight.bossJoint = boss.chest }
        if fight.halo == nil { fight.halo = Halo(.fights, assets: assets, boss: fight.bossJoint) }
        fight.halo?.advance(step.control, assets: assets, boss: fight.bossJoint)
        incubator = fight
        encounter?.scene.halo = fight.halo?.shown ?? []
    }

    // MARK: - The end

    /// Runs the events after the fight. Returns whether a scene has had this tick.
    mutating func advanceIncubator(raw: Int) -> Bool {
        switch incubator?.stage {
        case .fights:
            guard events.flags.contains(Flag.isBeaten), let ending = map.ending else { return false }

            beginEnd(ending)
            return advanceIncubator(raw: raw)
        case .dies(let scene): advance(scene, raw: raw)
        case .shows(let movie): advanceShow(of: movie)
        case .over, nil: return false
        }
        return true
    }

    /// The host leaves the scene and the movies at once.
    mutating func finishIncubator() {
        guard incubator?.isInScene == true else { return }

        script = nil
        for flag in [Flag.hasEnded, Flag.isOver, Flag.hasShownFirst, Flag.hasShownLast] { events.setFlag(flag) }
        leaveIncubator()
    }

    /// func_800E3D18
    private mutating func beginEnd(_ ending: IncubatorFinale) {
        encounter?.scene.clearForScene()
        encounter?.scene.muteMotor()
        encounter?.scene.isWeaponHidden = true
        encounter?.scene.injury.recover(to: Self.fullHealth, healing: 0)
        lens.showBorders()
        incubator?.stage = .dies(IncubatorDeathScene(ending, from: player.sample))
    }

    private mutating func advance(_ incoming: IncubatorDeathScene, raw: Int) {
        var scene = incoming
        let hasFallen = incubatorBoss?.fall?.isOver == true
        scene.tick(raw: raw, hasFallen: hasFallen, isBlack: screen.isBlack, player: &player)
        incubator?.stage = .dies(scene)
        if scene.shakes { vibration.play(.rumble) }
        previousStep = nil
        for effect in scene.effects {
            switch effect {
            case .fells: encounter?.scene.direct(MonsterIncubator.self) { $0.beginFall() }
            case .glows(let look): incubator?.halo?.change(to: look)
            case .speaks(let voice): voiceCue = voice
            case .stopsVoice: stopsVoice = true
            case .burns:
                let fires = combatAssets.map { FallingFires($0.monsterIncubator.fires) }
                encounter?.scene.fires = fires
            case .removesBoss: encounter?.scene.put(AbsentEnemy(), in: 0)
            case .covers: screen.start(.covers)
            case .leaves:
                endScene()
                return
            }
        }

        camera = CameraPose(scene.shot)
        lens.advance(active: true, seconds: Double(raw) / 4096)
        let place = CombatSpace.native(scene.bossPlace.position), yaw = GroanerMovement.units(scene.bossPlace.yaw)
        encounter?.scene.direct(MonsterIncubator.self) { $0.lie(at: place, yaw: yaw, fade: scene.fade) }
        let step = combatClock.next(raw: raw)
        encounter?.scene.tickEnemies(step, player: player, collision: collision, camera: camera)
        encounter?.scene.tickFires(step, isFed: scene.isFed, collision: collision)
        followIncubator(step)
        shine(from: scene.lamp.position, at: scene.litPlace.position, intensity: scene.intensity)
        tickMusic(isDead: false)
    }

    private mutating func endScene() {
        events.setFlag(Flag.hasEnded)
        events.setFlag(Flag.isOver)
        encounter?.scene.fires = nil
        incubator?.stage = .shows(.first)
        if movie != nil { script = .movie(ticks: 0) }
    }

    /// Waits for a movie, which has the screen to itself.
    private mutating func advanceShow(of current: IncubatorFight.Movie) {
        if case .movie(let ticks) = script {
            advanceMovie(ticks)
            return
        }

        switch current {
        case .first:
            events.setFlag(Flag.hasShownFirst)
            incubator?.stage = .shows(.last)
            if movie != nil { script = .movie(ticks: 0) }
        case .last:
            events.setFlag(Flag.hasShownLast)
            leaveIncubator()
            screen.start(.reveals)
        }
    }

    /// The staff roll follows in the story. In Combat Test Harry stays in the empty room.
    private mutating func leaveIncubator() {
        let place = map.ending.flatMap {
            $0.track.place(of: "HERO", at: SceneTimer.pictures(IncubatorFinale.lastPicture))
        }
        incubator?.stage = .over
        encounter?.scene.fires = nil
        encounter?.scene.put(AbsentEnemy(), in: 0)
        encounter?.scene.isWeaponHidden = false
        encounter?.scene.returnLight()
        encounter?.scene.standReady()
        if let place {
            player.place(at: [place.position.x, place.position.z], facing: place.yaw, collision: collision)
        }
        startFollowing()
    }
}
