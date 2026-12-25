import SH1Assets

/// The end of the fight on the roof of MAP4_S05.
extension World {
    /// The event flags of the fight: the moth has no health left, and it may go on to the next map.
    private static let defeatFlag = 350, leaveFlag = 352
    /// Where the scene puts Harry, on the map.
    private static let harryPlace = SIMD2<Float>(-120, -104)
    private static let shot = CameraCommand.shot(
        eye: [-118.22, -1.46, -105.67], target: [-119.97, 1.4, -107.85], cuts: true)
    /// EUR `g_Vab_InfoTable.volumeMin` of sound 1522.
    private static let soundTrim = StorySounds.Cue.omen.trim

    /// The level of the sound that swells while the moth falls. Nil when it is off.
    package var omenMix: CombatMix? {
        mothFall.map { CombatMix(attenuation: $0.attenuation, trim: Self.soundTrim) }
    }

    /// Runs the scene from the last hit on. Returns whether it has had this tick.
    mutating func advanceMothFall(raw: Int, dt: Float) -> Bool {
        if mothFall == nil {
            let isDefeated = encounter?.scene.enemies.contains { ($0 as? Floatstinger)?.control.isDefeated == true }
            guard isDefeated == true, !events.flags.contains(Self.defeatFlag) else { return false }

            events.setFlag(Self.defeatFlag)
            releaseMotor()
            mothFall = MothFallScene()
        }
        guard var scene = mothFall else { return false }

        let effects = scene.tick(raw: raw, isStill: player.speed == 0, isWhite: whiteScreen.isBlack)
        mothFall = scene
        for effect in effects { apply(effect) }
        guard mothFall != nil else { return true }

        if !scene.isStaged { holdHarry(raw: raw) }
        let old = (player: player, camera: roadCamera.pose)
        let cut = roadCamera.update(CameraSubject(player), seconds: dt, lens: lens)
        previousStep = (old.player, cut ? roadCamera.pose : old.camera)
        let ear = eye
        encounter?.scene.tickEnemies(combatClock.next(raw: raw), player: player, collision: collision, camera: ear)
        if scene.isOpening { lens.advance(active: false, seconds: Double(dt)) }
        tickMusic(isDead: false)
        return true
    }

    /// The host leaves the scene at once.
    mutating func finishMothFall() {
        whiteScreen = .clear
        leaveMothFall()
    }

    private mutating func apply(_ effect: MothFallScene.Effect) {
        switch effect {
        case .sounds:
            sceneSounds.append(StorySound(cue: .omen, mix: CombatMix(attenuation: 0, trim: Self.soundTrim)))
        case .cuts:
            // The original clears the blood and the smoke, and everything that Harry does ends.
            encounter?.scene.clearForScene()
            player.place(at: Self.harryPlace, facing: 0, collision: collision)
            lens.showBorders()
            roadCamera.apply(Self.shot)
        case .places: encounter?.scene.direct(Floatstinger.self) { $0.stage() }
        case .falls:
            encounter?.scene.direct(Floatstinger.self) { $0.fall() }
            whiteScreen.start(.covers, speed: MothFallScene.whiteSpeed)
        case .leaves:
            whiteScreen.start(.reveals)
            leaveMothFall()
        }
    }

    /// The story goes on to the hospital. In Combat Test Harry stays on the empty roof.
    private mutating func leaveMothFall() {
        mothFall = nil
        events.setFlag(Self.leaveFlag)
        encounter?.scene.put(AbsentEnemy(), in: 0)
        encounter?.scene.standReady()
        player.place(at: Self.harryPlace, facing: 0, collision: collision)
        startFollowing()
    }
}
