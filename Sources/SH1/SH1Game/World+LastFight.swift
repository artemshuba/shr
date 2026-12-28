import SH1Assets
import SHCore
import simd

/// The fights with the Incubator and with the Incubus in MAP7_S03, with the events that end them.
extension World {
    /// The camera of the button for the far view, func_800E14DC. Metres, native Y
    private enum View {
        /// The eye is this far in front of Harry and this far behind him, away from the boss.
        static let ahead: Float = 1.5, away: Float = 2.5
        /// Its height for the Incubator and for the Incubus.
        static let incubatorHeight: Float = 2.3, incubusHeight: Float = 1.4
        /// It looks at a point this far in front of the boss.
        static let near: Float = 1, targetHeight: Float = 0.8
    }

    /// Q12. func_800E3D18 and func_800E3C48 give Harry his health back.
    private static let fullHealth = 409_600

    /// The movie that is on, or the one that comes next.
    package var movie: StoryMedia? { visit?.movie ?? lastFight.map { media(of: $0.movie) } ?? map.media }
    /// Tells two movies of a map apart.
    package var movieNumber: Int { lastFight?.movie.rawValue ?? 0 }

    private var incubator: MonsterIncubator? {
        encounter?.scene.enemies.lazy.compactMap { $0 as? MonsterIncubator }.first
    }
    private var incubus: Incubus? { encounter?.scene.enemies.lazy.compactMap { $0 as? Incubus }.first }

    private func media(of movie: LastMovie) -> StoryMedia? {
        switch movie {
        case .farewell: map.media
        case .ruin, .escape: map.incubusEnding?.movie(movie)
        case .ending: map.ending?.lastMovie
        }
    }

    // MARK: - The fight

    /// Looks over Harry at the boss while the player holds the button. The roads of the map have the camera otherwise.
    mutating func aimAtLastBoss(looksAhead: Bool) {
        guard let lastFight, !lastFight.isInScene else { return }

        let boss: (place: SIMD3<Float>, eye: Float, target: Float)
        if let incubator {
            boss = (incubator.position, View.incubatorHeight, View.targetHeight)
        } else if let incubus {
            boss = (incubus.position, View.incubusHeight, -Float(incubus.lookHeight) / 4096)
        } else {
            return
        }
        guard looksAhead, farViewMode == .ahead else {
            roadCamera.apply(.release(cuts: false))
            return
        }

        let place = SIMD2(boss.place.x, boss.place.z), harry = SIMD2(player.position.x, player.position.z)
        let way = harry - place, distance = simd_length(way)
        let away = distance > 0 ? way / distance : [0, 1]
        let eye = harry + SIMD2(sin(player.yaw), -cos(player.yaw)) * View.ahead + away * View.away
        let target = place + away * View.near
        roadCamera.apply(
            .shot(eye: [eye.x, boss.eye, eye.y], target: [target.x, boss.target, target.y], cuts: false))
    }

    /// What follows the boss after its own update. The light around it changes on the frames of the original,
    /// Map_WorldObjectsUpdate.
    mutating func followLastBoss(_ step: CombatStep) {
        guard var fight = lastFight else { return }

        let isBeaten = incubator?.control.isBeaten == true || incubus?.control.phase == .hovers
        if isBeaten, encounter?.scene.injury.dead == false { events.setFlag(fight.beatenFlag) }
        // In the story the functions of the map draw the light.
        guard visit == nil, step.control > 0, let assets = combatAssets?.halo else { return }

        if let joint = incubator?.chest { fight.bossJoint = joint }
        if fight.halo == nil, fight.boss == .incubator {
            fight.halo = Halo(.fights, assets: assets, boss: fight.bossJoint)
        }
        fight.halo?.advance(step.control, assets: assets, boss: fight.bossJoint)
        lastFight = fight
        encounter?.scene.halo = fight.halo?.shown ?? []
    }

    // MARK: - The end

    /// Runs the events after the fight. Returns whether a scene has had this tick.
    mutating func advanceLastFight(raw: Int) -> Bool {
        guard let fight = lastFight else { return false }

        switch fight.stage {
        case .fights:
            guard events.flags.contains(fight.beatenFlag), let scene = deathScene(of: fight.boss) else { return false }

            beginEnd(with: scene)
            return advanceLastFight(raw: raw)
        case .plays(let scene): advance(scene, raw: raw)
        case .shows(let movie): advanceShow(of: movie)
        case .over: return false
        }
        return true
    }

    /// The host leaves the scenes and the movies at once.
    mutating func finishLastFight() {
        guard let fight = lastFight, fight.isInScene else { return }

        script = nil
        for flag in fight.endFlags { events.setFlag(flag) }
        leaveLastFight()
    }

    private func deathScene(of boss: LastFight.Boss) -> (any LastScene)? {
        switch boss {
        case .incubator: map.ending.map { IncubatorDeathScene($0, from: player.sample) }
        case .incubus: map.incubusEnding.map { IncubusDeathScene($0, from: player.sample) }
        }
    }

    /// func_800E3D18 and func_800E3B6C
    private mutating func beginEnd(with scene: any LastScene) {
        encounter?.scene.clearForScene()
        encounter?.scene.muteMotor()
        encounter?.scene.isWeaponHidden = true
        if lastFight?.boss == .incubator { encounter?.scene.injury.recover(to: Self.fullHealth, healing: 0) }
        lens.showBorders()
        lastFight?.stage = .plays(scene)
    }

    private mutating func advance(_ incoming: any LastScene, raw: Int) {
        var scene = incoming
        let hasFallen = incubator?.fall?.isOver == true
        scene.tick(
            LastSceneMoment(
                raw: raw, hasFallen: hasFallen, isBlack: screen.isBlack, isWhite: whiteScreen.isBlack,
                isChangingSong: storyMusic?.isChanging == true, voices: voices.state),
            player: &player)
        lastFight?.stage = .plays(scene)
        if scene.shakes { vibration.play(.rumble) }
        previousStep = nil
        for effect in scene.effects where effect != .leaves { run(effect, of: scene) }
        guard !scene.effects.contains(.leaves) else {
            leave(scene)
            return
        }

        camera = CameraPose(scene.shot)
        lens.advance(active: !scene.stage.opensBars, seconds: Double(raw) / 4096)
        placeBoss(scene.stage)
        let step = combatClock.next(raw: raw)
        encounter?.scene.tickEnemies(step, player: player, collision: collision, camera: camera)
        tickFires(of: scene, step)
        followLastBoss(step)
        shine(
            from: scene.stage.lamp.position, at: scene.stage.litPlace.position, intensity: scene.stage.intensity,
            preset: haze(of: scene.stage))
        streamSnow(isOn: scene.stage.snows, seconds: Double(raw) / 4096)
        tickMusic(isDead: false)
    }

    private mutating func run(_ effect: LastSceneEffect, of scene: any LastScene) {
        switch effect {
        case .fells: encounter?.scene.direct(MonsterIncubator.self) { $0.beginFall() }
        case .kills: encounter?.scene.direct(Incubus.self) { $0.die() }
        case .glows(let look): glow(look)
        case .speaks(let voice): speak(cue: voice)
        case .preparesVoice(let voice): prepareVoice(cue: voice)
        case .stopsVoice: voices.stop()
        case .steps: step(at: scene.harryPlace.position)
        case .burns(let place):
            let fires = combatAssets.map {
                FallingFires($0.fires, embers: $0.embers, around: place.map { CombatSpace.native($0) })
            }
            encounter?.scene.fires = fires
        case .removesBoss: encounter?.scene.put(AbsentEnemy(), in: 0)
        case .hums(let cue): encounter?.scene.hum(cue)
        case .hushes(let cue): encounter?.scene.hush(cue)
        case .changesSong(let song): storyMusic?.change(to: song)
        case .sets(let flag): events.setFlag(flag)
        case .covers: screen.start(.covers)
        case .reveals: screen.start(.reveals)
        case .whitens(let speed): whiteScreen.start(.covers, speed: speed)
        case .leaves: break
        }
    }

    /// func_800E1788. The light of the Incubus first shines in its last scene.
    private mutating func glow(_ look: Halo.Look) {
        guard let assets = combatAssets?.halo, let fight = lastFight else { return }

        if fight.halo == nil {
            lastFight?.halo = Halo(look, assets: assets, boss: fight.bossJoint)
        } else {
            lastFight?.halo?.change(to: look)
        }
    }

    private mutating func placeBoss(_ stage: LastStage) {
        let place = CombatSpace.native(stage.boss.position), yaw = GroanerMovement.units(stage.boss.yaw)
        encounter?.scene.direct(MonsterIncubator.self) { $0.lie(at: place, yaw: yaw, fade: stage.bossFade) }
        encounter?.scene.direct(Incubus.self) {
            $0.place(at: place, yaw: yaw)
            $0.fade = stage.bossFade
            $0.isGlowing = stage.bossGlows
        }
    }

    /// The fire looks at the steps on the frames of the original.
    private mutating func tickFires(of scene: any LastScene, _ step: CombatStep) {
        guard var order = scene.fires else {
            encounter?.scene.fires = nil
            return
        }

        order.passed = lastFight?.passedSteps ?? []
        let view = camera, projection = scene.shot.projection
        encounter?.scene.tickFires(
            step, order: order,
            project: {
                PALCamera.project(SIMD3<Float>($0) * [1, -1, -1] / 256, from: view, projection: projection)
            }, collision: collision)
        if step.control > 0 {
            lastFight?.passedSteps = []
        } else {
            lastFight?.passedSteps.append(order.step)
        }
    }

    /// WorldEnv_TransitionStart(17, 17) from preset 9. Nil for the light of the map.
    private func haze(of stage: LastStage) -> LightPreset? {
        guard let share = stage.haze, let ending = map.incubusEnding else { return nil }

        return ending.ruinLight.blended(with: ending.hazeLight, share: Float(share) / 4096)
    }

    // MARK: - What comes next

    private mutating func leave(_ scene: any LastScene) {
        encounter?.scene.fires = nil
        encounter?.scene.halo = []
        lastFight?.halo = nil
        lastFight?.passedSteps = []
        streamSnow(isOn: false, seconds: 0)
        switch scene {
        case is IncubatorDeathScene:
            events.setFlag(LastFight.Flag.incubatorHasDied)
            events.setFlag(LastFight.Flag.isOver)
            show(.farewell)
        case is EscapeScene:
            events.setFlag(LastFight.Flag.hasEscaped)
            events.setFlag(LastFight.Flag.isOver)
            encounter?.scene.injury.recover(to: Self.fullHealth, healing: 0)
            show(.escape)
        default:
            events.setFlag(LastFight.Flag.incubusHasDied)
            show(.ruin)
        }
    }

    private mutating func show(_ movie: LastMovie) {
        lastFight?.stage = .shows(movie)
        lastFight?.movie = movie
        if self.movie != nil { script = .movie(ticks: 0) }
    }

    /// Waits for a movie, which has the screen to itself.
    private mutating func advanceShow(of current: LastMovie) {
        if case .movie(let ticks) = script {
            advanceMovie(ticks)
            return
        }

        events.setFlag(current.shownFlag)
        switch current {
        case .farewell: show(.ending)
        case .ruin:
            guard let ending = map.incubusEnding else {
                show(.ending)
                return
            }

            lastFight?.stage = .plays(EscapeScene(ending, from: player.sample))
            lastFight?.movie = .escape
        case .escape:
            screen = .black
            whiteScreen = .clear
            show(.ending)
        case .ending:
            leaveLastFight()
            screen.start(.reveals)
        }
    }

    /// The staff roll follows in the story. In Combat Test Harry stays in the empty room.
    private mutating func leaveLastFight() {
        let place = map.ending.flatMap {
            $0.track.place(of: "HERO", at: SceneTimer.pictures(IncubatorFinale.lastPicture))
        }
        lastFight?.stage = .over
        whiteScreen = .clear
        streamSnow(isOn: false, seconds: 0)
        encounter?.scene.fires = nil
        encounter?.scene.halo = []
        encounter?.scene.hushAll()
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
