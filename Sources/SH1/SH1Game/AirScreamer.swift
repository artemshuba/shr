import SH1Assets

/// An outdoor BIRD slot, an Air Screamer or a Night Flutter. The practice preset enters an existing chase
/// instead of running a map event or choosing a patrol spawn.
package struct AirScreamer: Sendable {
    typealias Vector = SIMD3<Int>
    typealias Shape = AirFrames.Shape
    let assets: CombatAssets
    let species: AirSpecies
    var frames: AirFrames { assets.airFrames }
    var model: CharacterModel { species == .airScreamer ? assets.airScreamer : assets.nightFlutter }

    var control: AirControl
    var step = 1, mode = 2, timer = 16384
    var alert = false
    var positionQ12: Vector
    var movement: AirMovement
    var sense: AirSense
    var target: Vector
    var waypoint: Vector
    var baseFloor: Int
    var clock: AirPlayback
    var hull: AirHull
    var life: AirHealth
    var strike = AirStrike()
    var voice = AirVoice()
    var pain = false
    var hasDetectedPlayer = true
    /// AirScreamerFlag_16. A scene moves the bird without a sound.
    var isMuted = false
    /// The bird of the café does not get up again.
    var bleedsOut = false
    var role = AirRole.roaming
    var scale = AirPose.Scale.normal
    /// The chance that it comes back to its map after it has died, Q12. Nil for a bird without a row in a map.
    var returnChance: Int?
    var isCrossedOff = false
    /// Whether a leader has called a smaller bird that has not come yet.
    var callsHelp = false
    package private(set) var pose: AirPose
    package var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    var healthQ12: Int { life.value }
    var lowAimPriority: Bool { control == .grounded && healthQ12 > 0 }
    var cylinder: ActorCylinder { hull.cylinder(at: positionQ12) }
    var body: BodyVolume { hull.volume(at: positionQ12) }
    var yaw: Int { movement.yaw }
    var shape: Shape { frames[clock.key].shape }
    var attack: AirAttack? {
        control == .cafeBite ? .hoverBite : AirAttack.allCases.first { $0.control == control }
    }
    var standing: Bool { clock.active && (clock.motion == .standing || clock.motion == .walk) }
    var hovering: Bool { clock.active && clock.motion == .hover }
    var gliding: Bool { clock.active && clock.motion == .glide }

    /// The bird of the café, which waits for its scenes. See ``AirScreamer/fly(_:delta:)``.
    init(
        cafeAt p: Vector, yaw: Int, field: AirField, assets: CombatAssets, random: inout CombatRandom
    ) {
        self.init(.hoverBite, at: p, yaw: yaw, field: field, assets: assets, random: &random)
        control = .freeFlight
        step = 0
        mode = 3
        alert = true
        isMuted = true
        bleedsOut = true
        life.knockdown = 0
        clock = AirPlayback(.standing)
    }

    init(
        _ kind: AirAttack, species: AirSpecies = .airScreamer, at p: Vector, yaw: Int, field: AirField,
        assets: CombatAssets, random: inout CombatRandom
    ) {
        self.assets = assets
        self.species = species
        control = kind.pursue
        life = AirHealth(species, difficulty: field.difficulty, random: &random)
        positionQ12 = p
        movement = AirMovement(yaw: yaw)
        if kind == .scratch { movement.forward = 16384 }
        baseFloor = field.floor(p)
        target = field.player
        waypoint = target
        sense = AirSense(head: field.player &- [0, 6553, 0])
        clock = AirPlayback(kind.approach)
        let model = species == .airScreamer ? assets.airScreamer : assets.nightFlutter
        pose = AirPose(model: model, sample: clock.sample, position: p, yaw: yaw)
        let frames = assets.airFrames
        hull = AirHull(pose: pose, position: p, shape: frames[clock.key].shape, frames: frames)
    }

    mutating func change(_ next: AirControl) {
        if next == control { return }
        control = next
        step = 0
        if attack != nil { strike = AirStrike() }
    }

    mutating func hit(_ amount: Int, attack: Int, impulse: SIMD3<Float>) {
        guard life.value > 0 else { return }
        life.contact(amount, attack: attack)
        movement.impact &+= CombatSpace.native(impulse)
    }

    struct Contact {
        let kind: AirAttack
        let hit: MeleeSweep.Impact
    }

    mutating func advance(
        _ field: AirField, delta: Int, random: inout CombatRandom,
        spill: BloodLayout.Emit = BloodLayout.ignore
    ) -> Contact? {
        guard healthQ12 >= 0 else { return nil }
        let surface = field.ground(positionQ12)
        if ![0, 7, 12].contains(surface.material) { baseFloor = surface.height }
        // sharedFunc_800D4A80 caches this before the controller or ANM update.
        voice.sample(frames[clock.key], altitude: surface.height - positionQ12.y, material: surface.material)
        pain = false
        let incoming = shape
        timer = max(0, timer - delta)
        if control == .freeFlight {
            fly(field, delta: delta)
            return nil
        }
        sense.update(
            field: field, at: positionQ12, movement: movement, top: hull.top, control: control,
            shape: incoming, motion: clock.motion, mode: mode, alert: alert)
        if role.isLeader { mode = 0 }
        let drive = decide(field, delta: delta, random: &random, spill: spill)
        if pain { voice.hurt(dead: healthQ12 <= 0) }
        guard healthQ12 >= 0 else { return nil }
        movement.steer(drive, gliding: incoming == .gliding, delta: delta)
        let damage = movement.move(
            from: &positionQ12, hull: hull, shape: incoming, frames: frames,
            delta: delta, collision: field.collision, others: field.bodies)
        if damage > 0 { life.contact(damage, attack: -1) }
        positionQ12.y = max(positionQ12.y, field.ceilings.query(positionQ12).height - hull.top)
        let driver = AirPlayback.Driver(
            control: control, forward: movement.forward, turn: movement.yawSpeed,
            fall: movement.fall, altitude: field.floor(positionQ12) - positionQ12.y,
            dead: healthQ12 < 1)
        clock.advance(delta: delta, driver: driver)
        updatePose()
        var result: Contact?
        if let kind = attack, let player = field.playerBody.inner,
            let hit = strike.update(
                kind, clock: clock, pose: pose,
                eye: CombatSpace.world(positionQ12 &+ [0, hull.top, 0]),
                target: player, collision: field.collision)
        {
            voice.strike(kind)
            result = Contact(kind: kind, hit: hit)
        }
        hull = AirHull(pose: pose, position: positionQ12, shape: incoming, frames: frames, scale: scale)
        return result
    }

    /// - Parameter isStaged: Whether a scene has placed the bird, by its root instead of its body.
    mutating func updatePose(isStaged: Bool = false) {
        pose = AirPose(
            model: model, sample: clock.sample, position: positionQ12,
            yaw: yaw, pitch: movement.pitch, roll: movement.roll, bend: movement.bend,
            scale: scale, shiftRoot: !isStaged)
    }

    /// After the motion or the size has changed without an update.
    mutating func restoreBody() {
        updatePose()
        hull = AirHull(pose: pose, position: positionQ12, shape: shape, frames: frames, scale: scale)
    }

    func route(_ field: AirField) -> AirRoute {
        AirRoute(field: field, position: positionQ12, yaw: yaw, top: hull.top, shape: shape)
    }

    func angle(_ point: Vector) -> Int { AimOffset.wrap(AirField.angle(point &- positionQ12) - yaw) }

    mutating func decide(
        _ field: AirField, delta: Int, random: inout CombatRandom,
        spill: BloodLayout.Emit = BloodLayout.ignore
    ) -> AirDrive {
        if control == .alertGround { return wait(field, delta: delta, random: &random) }
        if control == .feeding { return feed(field, delta: delta, random: &random) }
        if control == .grounded { return grounded(field, delta: delta, random: &random, spill: spill) }
        switch control {
        case .groundRecoil, .groundFall, .hoverRecoil, .injuredBite, .injuredHover, .hoverFall, .glideRecoil,
            .glideFall:
            return reaction(field, delta: delta, random: &random)
        case .cafeAmbush, .cafePursue, .cafeWithdraw, .cafeBite, .cafeRecoil, .cafeFall:
            return fightInCafe(field, delta: delta, random: &random)
        default: break
        }
        if let kind = attack {
            let previous = step
            let result = kind.prepare(&clock, step: &step, hit: strike.hit)
            if previous == 2 && step == 3 { voice.attack() }
            _ = aim(kind, field: field, delta: delta, random: &random)
            let drive = AirDrive.strike(kind, angle: angle(target), rise: target.y - positionQ12.y, frames: frames)
            if !damaged(kind, field: field, multiplier: 4915, delta: delta) {
                let next = kind.resume(result, mode: &mode, random: &random)
                change(next)
            }
            return drive
        }
        let kind = control.attackGroup
        if control == kind.patrol || control == kind.guarding {
            return patrol(kind, field: field, delta: delta, random: &random)
        }
        if control == kind.disengage { return disengage(kind, field: field, delta: delta, random: &random) }
        if control == kind.watch || control == kind.investigate {
            return investigate(kind, field: field, delta: delta, random: &random)
        }
        if control == kind.evaluate { return evaluate(kind, field: field, delta: delta, random: &random) }
        if control == kind.evade { return evade(kind, field: field, delta: delta, random: &random) }
        let drive: AirDrive
        if control == kind.pursue {
            drive = pursue(kind, field: field, delta: delta, random: &random)
        } else if control == kind.withdraw {
            drive = withdraw(kind, field: field, random: &random)
        } else {
            precondition(control == kind.search, "Unsupported outdoor control")
            drive = search(kind, field: field, random: &random)
        }
        _ = damaged(kind, field: field, multiplier: 4096, delta: delta)
        return drive
    }
}
