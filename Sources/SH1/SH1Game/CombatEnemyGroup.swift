import SHCore
import SH1Assets
import simd

/// Player and listener values shared by every slot in one NPC pass.
/// The listener was sampled before movement, the attack target after it.
struct EnemyFrame {
    let step: CombatStep
    let player: TownPlayer
    let collision: TownCollision
    let armed, aiming: Bool
    let aimTime: Int
    let target: Int?
    let finisher: FinisherPlayback?
    let noise: Int
    let listener: CameraPose
    let listenerPlayer: SIMD3<Float>

    func targets(_ slot: Int) -> Bool { target == slot || finisher?.slot == slot }

    func sound(_ sample: CombatSound.Sample, at point: SIMD3<Float>, volume: Int, pitch: Int? = nil) -> CombatSound {
        CombatSound(sample, at: point, volume: volume, pitch: pitch, player: listenerPlayer, camera: listener)
    }
}

/// Keep group-wide sight and Creeper reply state with the slots. Replacing
/// the encounter on restart resets both, even when the preset is unchanged.
struct CombatEnemyGroup: Sendable {
    var enemies: [CombatActor]
    let rig: CombatRig
    let difficulty: CombatDifficulty
    private var awake = false
    private var pendingReplies = 0

    init(enemies: [CombatActor], rig: CombatRig, difficulty: CombatDifficulty) {
        self.enemies = enemies
        self.rig = rig
        self.difficulty = difficulty
    }

    /// Each slot sees changes made by earlier slots, including protection
    /// from a hit. Damage and blood draws precede post-motion sound draws.
    mutating func advance(
        _ frame: EnemyFrame, injury: inout PlayerInjury, effects: inout CombatEffects,
        sounds: inout [CombatSound], random: inout CombatRandom
    ) {
        let player = frame.player
        awake = awake || frame.armed || enemies.contains { simd_distance($0.point, player.groundPosition) < 4 }
        for i in enemies.indices {
            random.actor = i
            let hit = advanceEnemy(
                i, frame: frame, vulnerable: injury.protection == nil, effects: &effects, sounds: &sounds,
                random: &random)
            if let hit {
                injury.contact(
                    random.damageQ12(hit.attack.damage), from: i, sound: hit.sound, attack: hit.attack.rawValue)
                effects.hit(
                    at: hit.point, size: hit.attack.bloodSize, owner: -1, blood: .harry,
                    anchor: player.position + [0, 1.1, 0],
                    camera: frame.listener, surface: frame.collision.bloodSurface, random: &random)
            }
            emitEnemySounds(i, frame: frame, sounds: &sounds, random: &random)
            random.actor = nil
        }
    }

    private typealias EnemyHit = (attack: MeleeSweep.Attack, point: SIMD3<Float>, sound: CombatCue)

    private mutating func advanceEnemy(
        _ i: Int, frame: EnemyFrame, vulnerable: Bool, effects: inout CombatEffects,
        sounds: inout [CombatSound], random: inout CombatRandom
    ) -> EnemyHit? {
        let step = frame.step, player = frame.player, collision = frame.collision
        let box = frame.finisher?.box ?? .zero
        let obstacles: [ActorCylinder] = enemies.indices.compactMap { j in
            j != i && enemies[j].collidable ? rig.solid(enemies[j]) : nil
        }
        func spill(_ layout: BloodLayout, _ point: ParticlePoint, _ heading: Int, _ stream: inout CombatRandom) {
            effects.spill(
                layout, owner: i, at: point, yaw: heading,
                surface: collision.bloodSurface, random: &stream)
        }
        let hit: EnemyHit?
        switch enemies[i] {
        case .groaner(var dog):
            // charaGroupFlags[3] admits just one Groaner until landing or interruption.
            let canAttack = !enemies.contains(where: \.leaping) && vulnerable
            let bite = dog.advance(
                step, towards: player.position, awake: awake, canAttack: canAttack,
                collision: collision, random: &random, actors: obstacles, noise: frame.noise,
                targeted: frame.targets(i), cylinder: rig.cylinder(dog),
                playerCylinder: .harry(player.position, box: box),
                difficulty: difficulty, spill: spill)
            hit = bite.map { (.bite, $0, .bite) }
            enemies[i] = .groaner(dog)
        case .air(var bird):
            if bird.healthQ12 >= 0 {
                bird.voice.emit(bird.frames.sounds, health: bird.healthQ12) { sample, volume in
                    sounds.append(frame.sound(sample, at: bird.position, volume: volume))
                }
            }
            var field = AirField(player, collision: collision, assets: bird.assets, difficulty: difficulty)
            field.others = obstacles
            field.aiming = frame.aiming
            field.aimTime = frame.aimTime
            field.targeted = frame.targets(i)
            field.canAttack = vulnerable
            field.noise = frame.noise
            field.box = box
            if let contact = bird.advance(field, delta: step.delta, random: &random, spill: spill),
                let point = contact.hit.contacts.first?.point
            {
                hit = (contact.kind.attack, point, contact.kind == .scratch ? .bite : .beak)
            } else {
                hit = nil
            }
            enemies[i] = .air(bird)
        case .creeper(var actor):
            let available = vulnerable && !enemies.contains(where: \.leaping)
            let origin = actor.positionQ12
            let result = actor.advance(
                step, player: CombatSpace.native(player.position),
                box: box, noise: frame.noise, canAttack: available,
                targeted: frame.targets(i),
                collision: collision, others: obstacles, pending: &pendingReplies,
                random: &random, spill: spill)
            if let signal = result.signal {
                for j in enemies.indices where j != i {
                    guard case .creeper(var other) = enemies[j] else { continue }
                    other.state.listen(signal, offset: other.positionQ12 &- origin, pending: &pendingReplies)
                    enemies[j] = .creeper(other)
                }
            }
            if let cue = result.cue {
                sounds.append(frame.sound(.cue(cue), at: CombatSpace.world(origin), volume: 128))
            }
            hit = result.contact.map { (CreeperBite.attack, $0, .beak) }
            enemies[i] = .creeper(actor)
        case .scratcher(var actor):
            let available = vulnerable && !enemies.contains(where: \.leaping)
            let contact = actor.advance(
                step, player: CombatSpace.native(player.position),
                box: box, canAttack: available,
                targeted: frame.targets(i),
                collision: collision, others: obstacles, random: &random, spill: spill)
            hit = contact.map { ($0.kind.attack, $0.point, $0.kind == .ground ? .bite : .beak) }
            enemies[i] = .scratcher(actor)
        }
        return hit
    }

    private mutating func emitEnemySounds(
        _ i: Int, frame: EnemyFrame, sounds: inout [CombatSound], random: inout CombatRandom
    ) {
        if case .groaner(var dog) = enemies[i] {
            let point = dog.position
            dog.audio(delta: frame.step.delta, random: &random) { cue, volume, pitch in
                sounds.append(
                    frame.sound(.cue(cue), at: point, volume: volume, pitch: pitch))
            }
            enemies[i] = .groaner(dog)
        } else if case .scratcher(var actor) = enemies[i] {
            let point = actor.position
            actor.audio(delta: frame.step.delta, player: CombatSpace.native(frame.player.position), random: &random) {
                cue, volume, pitch in
                sounds.append(
                    frame.sound(.cue(cue), at: point, volume: volume, pitch: pitch))
            }
            enemies[i] = .scratcher(actor)
        }
    }
}
