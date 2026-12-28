import SH1Assets
import SHCore
import simd

/// The other end of the fight on the merry-go-round: Harry uses the Aglaophotis on Cybil.
extension World {
    /// Inventory_ItemUse, MAP6_S04: how close he has to be to her, in Q12 metres, and how much higher or lower.
    private static let treatRange = 2867, treatHeight = 1228
    /// Where Harry's foot hits the parasite on the disc's axes, Q12, and how much it bleeds.
    private static let stampPoint = SIMD3(61194, -204, 417_792), stampBlood = 3
    /// Particle emitter of `func_800E73B4`: Harry's right hand, and the mouth of the bottle in Q8.
    private static let hand = 10, bottleMouth = SIMD3(10, -17, 30)
    private static let cybilSlot = 0

    // MARK: - The item

    /// Whether the Aglaophotis reaches Cybil. `PLAYER_EXTRA.state` has to be PlayerState_None.
    var canTreatCybil: Bool {
        guard case .fights = carousel?.stage, let cybil, let scene = encounter?.scene, !scene.isBusy,
            scene.arms.phase == .lowered
        else { return false }

        let harry = CombatSpace.native(player.position), way = harry &- cybil.positionQ12, range = Self.treatRange
        guard abs(way.x) <= range, abs(way.z) <= range, abs(way.y) < Self.treatHeight else { return false }

        return (way.x * way.x) >> 12 + (way.z * way.z) >> 12 <= (range * range) >> 12
    }

    // MARK: - The scene

    mutating func beginRescue(of rescue: CarouselRescue) {
        releaseMotor()
        carousel?.stage = .rescues(CybilRescueScene(rescue))
    }

    mutating func advance(_ incoming: CybilRescueScene, raw: Int) {
        var scene = incoming
        let ear = camera, step = combatClock.next(raw: raw), angle = cybil?.ride.angle ?? carousel?.ride.angle ?? 0
        scene.tick(
            raw: raw, skip: skipRequested, screen: screen, angle: angle, voices: voices.state, player: &player)
        skipRequested = false
        previousStep = nil
        for effect in scene.effects { apply(effect, of: &scene, heardFrom: ear) }
        guard case .rescues = carousel?.stage else { return }

        camera = CameraPose(scene.shot)
        lens.advance(active: true, seconds: Double(raw) / 4096)
        for noise in scene.noises { play(noise, heardFrom: ear) }
        pour(from: scene, step)
        let source = fumeSource(scene.fumes.source)
        encounter?.scene.affect { field in
            scene.advanceFumes(step, from: source, random: &field.random)
            field.effects.fumes = scene.fumes.puffs
        }
        carousel?.stage = .rescues(scene)

        placeActors(of: scene)
        encounter?.scene.tickEnemies(step, player: player, collision: collision, camera: camera)
        if cybil == nil { _ = carousel?.ride.advance(step, drive: .stops, harrySpeed: 0) }
        encounter?.scene.moveLight(
            to: scene.lamp.position, direction: scene.lamp.direction, intensity: scene.lamp.intensity,
            hasFlare: scene.lamp.hasFlare)
        tickMusic(isDead: false)
    }

    /// The host leaves the scene at once, with everything that it does.
    mutating func finishRescue() {
        events.setFlag(CarouselFlag.parasiteLeaves)
        empty()
        leaveRescue()
        lateSounds = sceneSounds
    }

    private mutating func apply(
        _ effect: CybilRescueScene.Effect, of scene: inout CybilRescueScene, heardFrom ear: CameraPose
    ) {
        switch effect {
        case .begins:
            encounter?.scene.raiseHarry()
            encounter?.scene.muteMotor()
            encounter?.scene.silence(.carousel)
            encounter?.scene.isWeaponHidden = true
            encounter?.scene.isFlashlightOn = true
            encounter?.scene.direct(MonsterCybil.self) { $0.surrender() }
            lens.showBorders()
        case .directs(let phase):
            encounter?.scene.direct(MonsterCybil.self) { $0.act(phase) }
            if phase == .suffers { fumeSource(.cybil).map { scene.startFumes(at: $0) } }
        case .setFlag(let flag): events.setFlag(flag)
        case .speak(let message): speak(cue: CarouselRescue.voice(of: message))
        case .stopVoice: voices.stop()
        case .spawnsParasite: spawnParasite(at: scene.parasitePlace)
        case .dissolvesParasite: encounter?.scene.direct(Parasite.self) { $0.dissolve() }
        case .clearsParasite: encounter?.scene.direct(Parasite.self) { $0.leave() }
        case .tunesParasite(let place): tuneParasite(at: place, heardFrom: ear)
        case .silencesParasite: stop(.parasite)
        case .hurtsParasite: hurtParasite()
        case .empties: empty()
        case .fade(let fade, let speed): screen.start(fade, speed: speed)
        case .leave:
            leaveRescue()
            screen.start(.reveals)
        }
    }

    private mutating func placeActors(of scene: CybilRescueScene) {
        let her = CombatSpace.native(scene.cybilPlace.position), herYaw = GroanerMovement.units(scene.cybilPlace.yaw)
        encounter?.scene.direct(MonsterCybil.self) { $0.place(at: [her.x, her.z], yaw: herYaw) }
        let its = CombatSpace.native(scene.parasitePlace.position)
        let itsYaw = GroanerMovement.units(scene.parasitePlace.yaw)
        encounter?.scene.direct(Parasite.self) { $0.place(at: its, yaw: itsYaw) }
    }

    /// D_800ED5B4 and D_800ED5B8. Only the merry-go-round is left.
    private mutating func empty() {
        var ride = cybil?.ride ?? MerryGoRound()
        ride.idle()
        carousel?.ride = ride
        carousel?.hasLostChair = true
        encounter?.scene.put(AbsentEnemy(), in: Self.cybilSlot)
    }

    /// The story leaves the park. In Combat Test Harry stays in the tent.
    private mutating func leaveRescue() {
        if let cybil { carousel?.ride = cybil.ride }
        events.setFlag(CarouselFlag.isRescued)
        if let slot = parasiteSlot { encounter?.scene.put(AbsentEnemy(), in: slot) }
        encounter?.scene.affect { $0.effects.fumes = [] }
        for cue in [StorySounds.Cue.parasiteCry, .parasite] { stop(cue) }
        leaveCybil(at: map.finale.flatMap { CybilRescueScene.end(of: $0.rescue) })
    }

    // MARK: - The parasite

    private var parasiteSlot: Int? { encounter?.scene.enemies.firstIndex { $0 is Parasite } }

    private mutating func spawnParasite(at place: SceneTrack.Place) {
        guard let rescue = map.finale?.rescue else { return }

        encounter?.scene.add(
            Parasite(
                at: CombatSpace.native(place.position), yaw: GroanerMovement.units(place.yaw), assets: rescue))
    }

    /// `func_8005F6B0`
    private mutating func hurtParasite() {
        guard let slot = parasiteSlot, let parasite = encounter?.scene.enemies[slot] else { return }

        let collision = collision
        encounter?.scene.affect {
            $0.bleed(
                at: CombatSpace.world(Self.stampPoint), size: Self.stampBlood, owner: slot, blood: parasite.blood,
                anchor: parasite.position, on: collision)
        }
    }

    // MARK: - Effects

    /// Where the smoke rises from now, on the disc's axes in Q12.
    private func fumeSource(_ source: ParasiteFumes.Source) -> SIMD3<Int>? {
        let pose: EnemyPose? =
            switch source {
            case .cybil: cybil?.pose
            case .parasite: encounter?.scene.enemies.lazy.compactMap { ($0 as? Parasite)?.pose }.first
            }
        return pose?.joint(ParasiteFumes.Source.joint, point: source.point)
    }

    /// `func_800E73B4`, one drop in a frame of the original.
    private mutating func pour(from scene: CybilRescueScene, _ step: CombatStep) {
        guard scene.isPouring, step.control > 0, let cybil, let assets = combatAssets, let keys = map.finale?.heroKeys,
            let hand = assets.bone(
                Self.hand, sample: player.sample, keys: keys, at: player.position, facing: player.yaw)
        else { return }

        let point = hand.point(Self.bottleMouth) &<< 4
        encounter?.scene.affect {
            $0.effects.pour(at: point, owner: Self.cybilSlot, anchor: cybil.body.center, random: &$0.random)
        }
    }

    /// Sfx_WithFalloffAndPitchPlay
    private mutating func tuneParasite(at point: SIMD3<Float>, heardFrom ear: CameraPose) {
        let mix = CombatMix(
            loopAt: point, volume: CybilRescueScene.parasiteVolume, range: CombatField.loopRange,
            trim: trim(of: .parasite), player: player.position, camera: ear)
        sceneSounds.append(StorySound(cue: .parasite, mix: mix, order: .changes))
    }

    private mutating func stop(_ cue: StorySounds.Cue) {
        sceneSounds.append(StorySound(cue: cue, mix: CombatMix(attenuation: 0), order: .stops))
    }
}
