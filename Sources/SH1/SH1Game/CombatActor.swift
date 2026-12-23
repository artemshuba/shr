import SH1Assets

/// Slot numbers are stable through knockdown, death and retirement.
/// Camera, traces, effect owners and the renderer all use these indices.
package enum CombatActor: Sendable {
    case groaner(Groaner)
    case air(AirScreamer)
    case scratcher(HangedScratcher)
    case creeper(Creeper)

    var finishRadius: Int {
        switch self {
        case .air: 4915
        case .creeper: 2662
        default: 3481
        }
    }

    var position: SIMD3<Float> {
        switch self {
        case .groaner(let dog): dog.position
        case .air(let bird): bird.position
        case .scratcher(let s): s.position
        case .creeper(let s): s.position
        }
    }

    var point: SIMD2<Float> { [position.x, position.z] }
    var heading: Int {
        switch self {
        case .groaner(let dog): dog.movement.yaw
        case .air(let bird): bird.yaw
        case .scratcher(let s): s.yaw
        case .creeper(let s): s.yaw
        }
    }

    var healthQ12: Int {
        switch self {
        case .groaner(let dog): dog.healthQ12
        case .air(let bird): bird.healthQ12
        case .scratcher(let s): s.healthQ12
        case .creeper(let s): s.healthQ12
        }
    }

    var hp: Int { (healthQ12 + 4095) >> 12 }
    var collidable: Bool { healthQ12 >= 0 }

    var lowAimPriority: Bool {
        switch self {
        case .groaner(let dog): dog.lowAimPriority
        case .air(let bird): bird.lowAimPriority
        case .scratcher(let s): s.lowAimPriority
        case .creeper(let s): s.down && s.healthQ12 > 0
        }
    }

    var hasDetectedPlayer: Bool {
        switch self {
        case .groaner(let dog): dog.hasDetectedPlayer
        case .air(let bird): bird.hasDetectedPlayer
        case .scratcher: true
        case .creeper(let s): s.state.detected
        }
    }

    var leaping: Bool {
        if case .creeper(let actor) = self { return actor.state.locked }
        if case .scratcher(let actor) = self { return actor.state.locked }
        if case .groaner(let dog) = self { return dog.attacking }
        return false
    }

    mutating func hit(damageQ12: Int, attack: Int, heading: Float, impulse: SIMD3<Float>) {
        switch self {
        case .groaner(var dog):
            dog.hit(damageQ12: damageQ12, heading: heading, impulse: impulse)
            self = .groaner(dog)
        case .air(var bird):
            bird.hit(damageQ12, attack: attack, impulse: impulse)
            self = .air(bird)
        case .scratcher(var actor):
            actor.hit(damageQ12, impulse: impulse)
            self = .scratcher(actor)
        case .creeper(var actor):
            actor.hit(damageQ12, impulse: impulse)
            self = .creeper(actor)
        }
    }
}

extension CombatRig {
    func volume(_ actor: CombatActor) -> BodyVolume {
        switch actor {
        case .groaner(let dog): body(dog)
        case .air(let bird): bird.body
        case .scratcher(let s): s.body
        case .creeper(let s): s.body
        }
    }

    func solid(_ actor: CombatActor) -> ActorCylinder {
        switch actor {
        case .groaner(let dog): cylinder(dog)
        case .air(let bird): bird.cylinder
        case .scratcher(let s): s.cylinder
        case .creeper(let s): s.cylinder
        }
    }
}

extension AirField {
    init(_ player: TownPlayer, collision: TownCollision, assets: CombatAssets, difficulty: CombatDifficulty) {
        let p = CombatSpace.native(player.position)
        self.init(
            player: p, yaw: GroanerMovement.units(player.yaw), heading: GroanerMovement.units(player.travelHeading),
            speed: GroanerMovement.q(player.speed), difficulty: difficulty, collision: collision,
            ceilings: AirCeilings(assets.ceilings, around: p))
    }
}

extension CombatOpponents {
    var approach: AirAttack? {
        switch self {
        case .groaners, .scratcherCeiling, .scratcherGround, .creepers: nil
        case .ground: .standBite
        case .hover: .hoverBite
        case .glide: .scratch
        }
    }

    func spawn(
        spawns: [SIMD2<Float>], stats: GroanerStats?, player: TownPlayer?, rig: CombatRig,
        collision: TownCollision, rules: CombatRules, random: inout CombatRandom
    ) -> [CombatActor] {
        defer { random.actor = nil }
        if self == .creepers, let assets = rig.assets, let player {
            // Street practice pair. MAP5_S00 uses step 3 for the first
            // two slots. Keep both eligible for the idle call and reply.
            let yaw = GroanerMovement.units(player.yaw)
            let origin = CombatSpace.native(player.position)
            let mid = origin &+ AirField.offset(12288, yaw)
            return [3072, -3072].enumerated().map { i, side in
                var p = mid &+ AirField.offset(side, yaw + 1024)
                p.y = collision.streetSurface([p.x, p.z]).height
                let facing = EnemyBearing(origin &- p, yaw: 0).heading
                random.actor = i
                return .creeper(
                    Creeper(
                        at: p, yaw: facing, difficulty: rules.difficulty,
                        assets: assets.creeper, random: &random))
            }
        }
        if (self == .scratcherCeiling || self == .scratcherGround), let assets = rig.assets, let player {
            let yaw = GroanerMovement.units(player.yaw)
            let p = CombatSpace.native(player.position) &+ AirField.offset(8192, yaw)
            random.actor = 0
            return [
                .scratcher(
                    HangedScratcher(
                        overhead: self == .scratcherCeiling, at: p, yaw: (yaw + 2048) & 4095,
                        difficulty: rules.difficulty, assets: assets.scratcher, random: &random))
            ]
        }
        if let approach, let assets = rig.assets, let player {
            let field = AirField(player, collision: collision, assets: assets, difficulty: rules.difficulty)
            var p = field.player &+ AirField.offset(approach == .scratch ? 12288 : 8192, field.yaw)
            p.y = approach == .standBite ? field.floor(p) : field.player.y - 6553
            random.actor = 0
            let bird = AirScreamer(
                approach, at: p, yaw: (field.yaw + 2048) & 4095,
                field: field, assets: assets, random: &random)
            return [.air(bird)]
        }
        return spawns.enumerated().map { i, point in
            random.actor = i
            return .groaner(
                Groaner(point, collision: collision, stats: stats ?? GroanerStats(random: &random, rules: rules)))
        }
    }
}

extension Weapon {
    var shotID: Int {
        switch self {
        case .handgun: 32
        case .rifle: 33
        case .shotgun: 34
        case .blaster: 35
        default: preconditionFailure("Only ranged attacks have shot IDs")
        }
    }
}
