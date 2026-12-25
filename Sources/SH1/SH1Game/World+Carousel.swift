import SH1Assets
import SHCore
import simd

/// The fight on the merry-go-round of MAP6_S04, with the events that divide and end it.
extension World {
    /// The event flags of the fight.
    private enum Flag {
        static let hasDisarmed = 445, isGunPhaseOver = 444, isDefeated = 446, isOver = 447, isFree = 450
        /// She rides a horse, or the merry-go-round still turns after that.
        static let rides = 455
        /// The scene of her death has ended, and its movie before it.
        static let hasEnded = 463, hasShown = 470
    }

    /// Where the scene with the pistol puts Harry, on the map.
    private static let harryPlace = SIMD2<Float>(23, -103), harryYaw = Float.pi * 3 / 4
    private static let pistolEye = SIMD3<Float>(18, 1.5, -94.5), pistolTarget = SIMD3<Float>(18, 1.3, -96)

    /// What turns and moves in the tent.
    package var movingParts: [MovingPart] {
        if let parts = lastFight?.scene?.stage.parts { return parts }
        guard carousel != nil, let combatAssets else { return [] }

        return (cybil?.ride ?? MerryGoRound()).parts(horses: combatAssets.monsterCybil.horses)
    }

    private var cybil: MonsterCybil? {
        encounter?.scene.enemies.lazy.compactMap { $0 as? MonsterCybil }.first
    }

    // MARK: - Camera

    /// Aims the camera at Harry from the other side of the merry-go-round's middle.
    ///
    /// - Parameter isNew: Whether the picture cuts to the ideal place.
    mutating func aimCarousel(looksAhead: Bool, isNew: Bool, seconds dt: Float) {
        guard var fight = carousel else { return }

        if isNew { fight.camera.reset() }
        let shot = fight.camera.update(
            harry: [player.position.x, -player.position.z], yaw: player.yaw, looksAhead: looksAhead, seconds: dt)
        carousel = fight
        roadCamera.apply(.shot(eye: shot.eye, target: shot.target, cuts: true))
    }

    // MARK: - Events

    /// Runs the events of the fight. Returns whether a scene has had this tick.
    mutating func advanceCarousel(raw: Int, dt: Float) -> Bool {
        guard let fight = carousel else { return false }

        if cybil?.ride.speed ?? 0 != 0 { events.setFlag(Flag.rides) } else { events.clearFlag(Flag.rides) }
        switch fight.stage {
        case .over: return false
        case .fights: return beginScene(raw: raw, dt: dt)
        case .disarms(let scene): advance(scene, raw: raw, dt: dt)
        case .ends: advanceEnd(raw: raw, dt: dt)
        case .shows: advanceShow()
        case .dies(let scene): advance(scene, raw: raw)
        }
        return true
    }

    /// The host leaves the scenes at once.
    mutating func finishCarousel() {
        switch carousel?.stage {
        case .disarms:
            encounter?.scene.direct(MonsterCybil.self) { $0.freeze(false) }
            leaveDisarming()
        case .ends, .shows, .dies:
            script = nil
            events.setFlag(Flag.hasShown)
            events.setFlag(Flag.hasEnded)
            leaveFinale()
        case .fights, .over, nil: break
        }
    }

    /// The rows of the events wait for what Cybil has set. The one of the pistol comes first.
    private mutating func beginScene(raw: Int, dt: Float) -> Bool {
        guard let cybil, encounter?.scene.injury.dead == false else { return false }

        if cybil.control.isDone, !events.flags.contains(Flag.hasDisarmed) {
            events.setFlag(Flag.isGunPhaseOver)
            carousel?.stage = .disarms(DisarmScene())
            return advanceCarousel(raw: raw, dt: dt)
        }
        guard !cybil.isAlive else { return false }

        events.setFlag(Flag.isDefeated)
        releaseMotor()
        carousel?.stage = .ends
        screen.start(.covers)
        return advanceCarousel(raw: raw, dt: dt)
    }

    // MARK: - The pistol

    private mutating func advance(_ incoming: DisarmScene, raw: Int, dt: Float) {
        var scene = incoming
        let effect = scene.tick(raw: raw, hasThrown: cybil?.control.hasDisarmed == true)
        carousel?.stage = .disarms(scene)
        switch effect {
        case .cuts: beginDisarming()
        case .letsGo: encounter?.scene.direct(MonsterCybil.self) { $0.freeze(false) }
        case .leaves:
            leaveDisarming()
            return
        case nil: break
        }

        holdHarry(raw: raw)
        previousStep = nil
        roadCamera.update(CameraSubject(player), seconds: dt, lens: lens)
        let ear = roadCamera.pose
        encounter?.scene.tickEnemies(combatClock.next(raw: raw), player: player, collision: collision, camera: ear)
        shine(from: Self.pistolEye, at: Self.pistolTarget)
        tickMusic(isDead: false)
    }

    private mutating func beginDisarming() {
        encounter?.scene.raiseHarry()
        releaseMotor()
        player.place(at: Self.harryPlace, facing: Self.harryYaw, collision: collision)
        encounter?.scene.direct(MonsterCybil.self) {
            $0.beginDisarming()
            $0.freeze(true)
        }
        encounter?.scene.isFlashlightOn = true
        lens.showBorders()
        roadCamera.apply(.shot(eye: Self.pistolEye, target: Self.pistolTarget, cuts: true))
    }

    private mutating func leaveDisarming() {
        carousel?.stage = .fights
        events.setFlag(Flag.isGunPhaseOver)
        events.setFlag(Flag.hasDisarmed)
        encounter?.scene.direct(MonsterCybil.self) { $0.beginLastPhase() }
        encounter?.scene.returnLight()
        encounter?.scene.standReady()
        startFollowing()
        // The black bars go away while the fight already goes on.
        lens.showBorders()
    }

    // MARK: - The end

    /// SysState_Fmv_Update. Everything goes on until the picture is black, and only Harry has no controls.
    private mutating func advanceEnd(raw: Int, dt: Float) {
        guard !screen.isBlack else {
            previousStep = nil
            carousel?.stage = .shows
            if map.media != nil { script = .movie(ticks: 0) }
            return
        }

        let old = (player: player, camera: roadCamera.pose)
        aimCarousel(looksAhead: false, isNew: false, seconds: dt)
        holdHarry(raw: raw)
        roadCamera.update(CameraSubject(player), seconds: dt, lens: lens)
        previousStep = (old.player, old.camera)
        let ear = roadCamera.pose
        encounter?.scene.tickEnemies(combatClock.next(raw: raw), player: player, collision: collision, camera: ear)
        tickMusic(isDead: false)
    }

    /// Waits for the movie, which has the screen to itself.
    private mutating func advanceShow() {
        if case .movie(let ticks) = script {
            advanceMovie(ticks)
            return
        }

        events.setFlag(Flag.hasShown)
        if let finale = map.finale {
            carousel?.stage = .dies(CybilDeathScene(finale))
        } else {
            leaveFinale()
        }
    }

    private mutating func advance(_ incoming: CybilDeathScene, raw: Int) {
        var scene = incoming
        let effect = scene.tick(raw: raw, isSkipped: skipRequested, isBlack: screen.isBlack, player: &player)
        skipRequested = false
        carousel?.stage = .dies(scene)
        switch effect {
        case .begins:
            encounter?.scene.raiseHarry()
            encounter?.scene.muteMotor()
            encounter?.scene.isWeaponHidden = true
            encounter?.scene.isFlashlightOn = true
        case .reveals:
            screen.start(.reveals)
        case .fades:
            events.setFlag(Flag.hasEnded)
            screen.start(.covers, speed: CybilDeathScene.fadeSpeed)
        case .leaves:
            leaveFinale()
            screen.start(.reveals)
            return
        case nil: break
        }

        previousStep = nil
        if let shot = scene.shot {
            camera = CameraPose(shot)
            lens.advance(active: true, seconds: Double(raw) / 4096)
        }
        let place = CombatSpace.native(scene.cybilPlace.position), yaw = GroanerMovement.units(scene.cybilPlace.yaw)
        encounter?.scene.direct(MonsterCybil.self) { $0.lie(at: [place.x, place.z], yaw: yaw) }
        encounter?.scene.tickEnemies(combatClock.next(raw: raw), player: player, collision: collision, camera: camera)
        shine(from: scene.lamp.position, at: scene.litPlace.position)
        tickMusic(isDead: false)
    }

    /// The story leaves the park. In Combat Test Harry stays in the tent.
    private mutating func leaveFinale() {
        let place = carousel?.finale?.harryPlace
        carousel?.stage = .over
        events.setFlag(Flag.isOver)
        events.setFlag(Flag.isFree)
        encounter?.scene.put(AbsentEnemy(), in: 0)
        encounter?.scene.isWeaponHidden = false
        encounter?.scene.returnLight()
        encounter?.scene.standReady()
        if let place {
            player.place(at: [place.position.x, place.position.z], facing: place.yaw, collision: collision)
        }
        startFollowing()
    }

    /// The flashlight leaves Harry's chest for the place of a scene, and there is no flare in the lens.
    ///
    /// - Parameters:
    ///   - intensity: `g_SysWork.lightIntensity` in Q12. Without one the light burns evenly.
    ///   - preset: The light of the world that goes with it. Nil for that of the map.
    mutating func shine(
        from point: SIMD3<Float>, at target: SIMD3<Float>, intensity: Int = 4096, preset: LightPreset? = nil
    ) {
        guard simd_distance(point, target) > 0 else { return }

        encounter?.scene.moveLight(
            to: point, direction: simd_normalize(target - point), intensity: intensity, preset: preset)
    }
}
