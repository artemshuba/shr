import Foundation
import SHCore
import SH1Assets
import simd

/// Harry among enemies: the practice encounter, or the story, where he has only what he has found.
///
/// The scene owns the update order and Harry's full-body actions: finishing moves,
/// injuries and the struggle in a hold. ``WeaponController`` owns the armed
/// upper body, ``CombatEnemyGroup`` the enemies. Both write to ``CombatField``.
package struct CombatScene: Sendable {
    /// Radians per second for a body that follows a locked enemy.
    private static let focusTurnRate: Float = 2 * .pi
    /// Where a lock looks from, metres above the ground.
    private static let eyeHeight: Float = 1.4

    /// What Harry has in his hands.
    enum Grip: Equatable, Sendable {
        case empty
        case weapon(Weapon)
    }

    /// Q8(1/2)
    private static let splashVolume = 128
    /// Q8(1/8), and the noise of a fall.
    private static let gaspVolume = 32, gaspNoise: UInt8 = 128

    package var weapon: Weapon { arms.weapon }
    /// Whether Harry has a weapon in his hands. Without one he also has no finishing moves.
    package var isArmed: Bool
    /// The story goes on around his body, and hands him his weapons one by one.
    let isStory: Bool
    /// Whether a menu covers the world.
    private(set) var isHidden = false
    /// The weapons that he can take in his hands.
    var carried: [Weapon]
    /// What he takes in his hands next, or an empty hand.
    private(set) var nextGrip: Grip?
    /// Harry lies still. The story goes on from here.
    var fallIsOver: Bool { injury.fallIsOver }
    /// Whether an enemy, or what it did, keeps Harry from acting on his own.
    /// Player_IsBusy. A raised weapon, a kick or a hit keeps him from every button of an event.
    var isBusy: Bool {
        injury.dead || reacting || finisher != nil || arms.phase != .lowered && arms.phase != .lowering
    }
    /// What the enemies see Harry by.
    private(set) var light: EnemyLight
    package var sounds: [CombatSound] { field.sounds }
    package var loops: [CombatLoop] { field.loops + hums }
    package var effects: CombatEffects { field.effects }
    package var strayShots: StrayShots { field.strayShots }
    package var gasVoices: [GasVoice] {
        isHidden ? [] : arms.gas.voices(weapon, player: field.listener.player, camera: field.listener.camera)
    }
    /// One figure per slot. The slot numbers are stable for the whole encounter.
    package var figures: [EnemyFigure?] { group.enemies.map(\.figure) }
    /// What the last boss throws, and then the fire that falls around it, or what a scene of the story has of them. Nil
    /// without all of it.
    package var lightning: LightningPicture? {
        if let fires { return LightningPicture(fires) }
        if let staged { return staged }

        for enemy in group.enemies {
            switch enemy {
            case let boss as MonsterIncubator where boss.fall == nil:
                return LightningPicture(boss.lightning, palette: boss.assets.lightning.palette, wave: boss.wave)
            case let boss as Incubus where boss.control.runsLightning:
                return LightningPicture(boss.lightning, palette: boss.assets.lightning.palette)
            default: continue
            }
        }
        return nil
    }
    /// The fire that falls as the last boss dies.
    var fires: FallingFires?
    /// What the functions of the last room draw in a scene of the story.
    var staged: LightningPicture?
    /// The lasting sounds of a scene, which come from everywhere.
    private var hums = [CombatLoop]()
    /// The light around the last boss.
    package internal(set) var halo: [HaloCone] = []
    package var status: CombatStatus {
        let ammunition = arms.ammunition
        return CombatStatus(
            rules: arms.rules, weapon: weapon, rounds: weapon.hasMagazine ? arms.rounds : nil,
            reserve: !weapon.hasMagazine || ammunition.unlimited ? nil : ammunition[weapon].reserve,
            powerSeconds: weapon.isGasPowered ? (arms.gas.remaining + 4095) >> 12 : nil,
            unlimited: ammunition.unlimited, hp: injury.hp,
            enemies: group.enemies.count(where: \.isAlive),
            reloading: arms.phase == .reload, flashlight: night?.flashlight)
    }

    /// The voice that the fight has begun since the last ``clearSounds()``, by its number for SD_Call.
    var voiceCommand: Int? { field.voiceCommand }
    /// Whether a modern lock holds an enemy.
    package var isTargetLocked: Bool { arms.aim.focus?.slot != nil }
    var isWeaponReady: Bool { arms.phase != .lowered || arms.input.aim }
    var hasTarget: Bool { isTargetLocked || arms.phase != .lowered && arms.aim.target != nil }
    package var twist: Float { arms.aim.flex.yawAngle }
    package var pitch: Float { arms.aim.flex.pitchAngle }
    package var overlay: PoseSample? { arms.overlay }
    package var torsoPose: PoseSample? { arms.torsoPose }
    package var fullBody: PoseSample? {
        reactionPose ?? finisher?.playback.pose
    }
    /// What a blow, a hold or a fall makes of him while he lives.
    private var reactionPose: PoseSample? {
        injury.pin?.playback.pose ?? (injury.reacting ? injury.animation?.pose : nil)
    }
    /// Whether the weapon is in the picture.
    package var showsWeapon: Bool { isArmed && fall == nil && !isWeaponHidden }
    package var fall: PoseSample? { injury.dead ? injury.animation?.pose : nil }
    package var reacting: Bool { injury.reacting || injury.pin != nil }
    package var reaction: HarryReaction { injury.bank }
    /// The poses that a full-body action blends from.
    package private(set) var actionFrom: PoseSample?
    package private(set) var actionUpper: PoseSample?
    package var actionBlend: Float {
        let playback = injury.pin?.playback ?? injury.animation ?? finisher?.playback
        return Float(playback?.blend ?? 4096) / 4096
    }

    /// The light of the dark map, or nil by day.
    package var night: NightLight?
    /// ItemToggleFlag_FlashlightOff, while the map has no use for the flashlight.
    private var keepsFlashlightOn = true
    /// Whether the flashlight is on, or would be in the dark.
    var isFlashlightOn: Bool {
        get { night?.isOn ?? keepsFlashlightOn }
        set {
            keepsFlashlightOn = newValue
            night?.isOn = newValue
        }
    }
    /// func_8003D03C. A scene shows Harry without the weapon in his hand.
    var isWeaponHidden = false
    var arms: WeaponController
    var injury: PlayerInjury
    private(set) var field: CombatField
    private var engineShake = EngineShake()
    private(set) var finisher: FinisherPlayback?
    var enemies: [any CombatEnemy] { group.enemies }
    /// The boss as the music hears it.
    var boss: MusicScene.Boss? {
        enemies.lazy.compactMap(\.musicBoss).first
    }
    /// Where the living enemies are, for what only decorates the street.
    package var standing: [SIMD3<Float>] { enemies.filter(\.isAlive).map(\.position) }
    private var group: CombatEnemyGroup
    private var feet = PlayerFootsteps()
    private var struggle = StruggleInput()
    private var captor: Int?  // the slot that has Harry
    private var cameraTracker = CameraEnemy.Tracker()
    private let rig: CombatRig
    private var assist = ControlAssist()

    init(
        collision: TownCollision, rig: CombatRig, spawns: [SIMD2<Float>] = [[-5.5, -146], [-8, -143]],
        stats: GroanerStats? = nil, random: CombatRandom = CombatRandom(), rules: CombatRules = CombatRules(),
        player: TownPlayer? = nil, lamp: MapLamp? = nil
    ) {
        self.rig = rig
        isArmed = true
        isStory = false
        carried = Weapon.allCases
        light = .day
        arms = WeaponController(rules: rules)
        let on = collision.location == .roof ? LightEnvironment.brightOn : .on
        night = lamp != nil || collision.location.isDark || rules.time == .night ? NightLight(lamp: lamp, on: on) : nil
        injury = PlayerInjury(difficulty: rules.difficulty, location: collision.location)
        field = CombatField(random: random)
        group = CombatEnemyGroup(
            EncounterSpawner(rules: rules, form: rig.groaner, collision: collision)
                .spawn(assets: rig.assets, player: player, points: spawns, stats: stats, random: &field.random))
    }

    /// An encounter of the story. Harry has empty hands.
    init(
        enemies: [any CombatEnemy], rig: CombatRig, light: EnemyLight, random: CombatRandom,
        difficulty: CombatDifficulty, location: Location, condition: StoryCondition = StoryCondition(),
        night: NightLight? = nil, beam: BlasterColor = .red
    ) {
        self.rig = rig
        self.light = light
        self.night = night
        isStory = true
        carried = condition.weapons
        arms = WeaponController(rules: CombatRules(difficulty: difficulty, blasterColor: beam))
        arms.ammunition = condition.ammunition
        isArmed = condition.weaponInHand != nil
        if let weapon = condition.weaponInHand { arms.hold(weapon) }
        injury = PlayerInjury(
            difficulty: difficulty, location: location, health: condition.health, healing: condition.healing)
        keepsFlashlightOn = condition.isFlashlightOn
        field = CombatField(random: random)
        group = CombatEnemyGroup(enemies)
    }

    // MARK: - Host

    mutating func key(_ key: CombatKey, down: Bool) {
        if isStory, case .select(let weapon) = key {
            if down && !reacting && carried.contains(weapon) { choose(weapon) }
            return
        }
        guard isArmed || isStory else { return }

        arms.input.set(key, down: down, phase: arms.phase, reacting: reacting, finishing: finisher != nil)
    }

    /// What the options change about the fight, other than the aim, which belongs to the rules.
    mutating func follow(_ options: GameOptions) {
        arms.input.switchesAim = !options.holdsToAim
        field.effects.bloodColor = options.bloodColor
    }

    /// Several presses before the next poll keep counting from the pending choice.
    mutating func cycleWeapon(by step: Int) {
        guard !isStory else {
            cycleGrip(by: step)
            return
        }

        let weapons = Weapon.allCases
        let current = weapons.firstIndex(of: arms.input.selection ?? weapon) ?? 0
        let next = (current + step + weapons.count) % weapons.count
        key(.select(weapons[next]), down: true)
    }

    /// Asks a modern lock for the next enemy on one side, 1 for clockwise.
    mutating func switchTarget(to side: Int) {
        arms.aim.focus?.requestSwitch(to: side)
    }

    /// SysState_Gameplay_Update ignores the button once Harry is dead.
    mutating func toggleFlashlight() {
        guard injury.health > 0, night?.flashlight != nil else { return }

        night?.isOn.toggle()
    }

    mutating func stop() {
        arms.releaseInput()
    }

    /// func_8003943C. A menu covers the world and silences the motor of a gas tool and the worms. The Split Head
    /// roars on.
    mutating func hide() {
        guard !isHidden else { return }

        isHidden = true
        for cue in [CombatCue.wormHum, .wormGurgle] { field.stopLoop(cue) }
        direct(Bloodsucker.self) { $0.interruptVoice() }
    }

    mutating func show() { isHidden = false }

    /// What has happened since the last call.
    mutating func takeCount() -> FightCount {
        defer { field.count = FightCount() }

        return field.count
    }

    mutating func clearSounds() {
        field.sounds.removeAll(keepingCapacity: true)
        field.voiceCommand = nil
    }

    /// What has made the controller shake since the last call.
    mutating func takeShakes() -> [Vibration.Request] {
        defer { field.shakes.removeAll(keepingCapacity: true) }
        return field.shakes
    }

    mutating func cameraSubject(_ player: TownPlayer, turnRate: Float, elapsed: Int) -> CameraSubject {
        var subject = CameraSubject(player, turnRate: turnRate)
        subject.enemy = cameraTracker.update(
            center: subject.center, elapsed: elapsed,
            aimedAt: arms.tracking ? arms.aim.target : nil, count: group.enemies.count
        ) { slot in
            let enemy = group[slot]
            return CameraEnemy.Actor(
                position: enemy.position, health: enemy.healthQ12, knockedDown: enemy.yieldsCamera,
                anchor: enemy.cameraAnchor)
        }
        return subject
    }

    // MARK: - Update order

    mutating func tick(
        _ step: CombatStep, player: inout TownPlayer, controls: Set<Control>, stick: PlayerStick = .neutral,
        heading: MoveHeading? = nil, running: Bool, collision: TownCollision, camera: CameraPose? = nil,
        assist: ControlAssist = ControlAssist(), demoSeed: UInt32? = nil
    ) {
        guard step.delta > 0 else { return }

        tickHarry(
            step, player: &player, controls: controls, stick: stick, heading: heading, running: running,
            collision: collision, camera: camera, assist: assist, demoSeed: demoSeed)
        tickOthers(step, player: player, collision: collision)
    }

    /// The first half of ``tick(_:player:controls:stick:heading:running:collision:camera:assist:demoSeed:)``.
    /// Behind it, and before ``tickOthers(_:player:collision:)``, new enemies can come: Game_NpcRoomInitSpawn.
    mutating func tickHarry(
        _ step: CombatStep, player: inout TownPlayer, controls: Set<Control>, stick: PlayerStick, heading: MoveHeading?,
        running: Bool, collision: TownCollision, camera: CameraPose?, assist: ControlAssist, demoSeed: UInt32?
    ) {
        guard step.delta > 0 else { return }

        self.assist = assist

        // GameState_InGame restores the frame seed before player, combat and NPC updates.
        field.random.restoreDemoSeed(demoSeed)
        beginFrame(step, player: player, camera: camera)
        let hurtCue = receiveDamage(player: &player, collision: collision)
        advanceMotor(step)
        // ReceiveDamage writes 64 before Player_LogicUpdate halves it.
        if hurtCue { field.noise = 32 } else { field.noise >>= 1 }

        let poll = step.control > 0, phase = arms.phase
        arms.input.trigger.sample(poll: poll, aimedGun: !weapon.isMelee && phase != .lowered && phase != .lowering)
        arms.input.sampleAim(
            poll: poll, isHeeded: phase == .aiming || phase == .lowered && player.motor?.canReady != false)
        let injured = injury.animation != nil, reactionPose = self.reactionPose, bank = reaction
        let pressed = struggle.sample(
            StruggleInput.buttons(
                controls: controls, aim: arms.input.isAimHeld, run: running != player.habits.reversesRun,
                action: arms.input.attack),
            poll: poll)
        injury.heal(delta: step.delta)
        if injury.hasFallen && player.position.y < -PlayerFall.deadlyDepth {
            dieOfFall(&player, collision: collision)
        } else if let cue = injury.advance(delta: step.delta, control: step.control) {
            field.play(.cue(cue), at: player.position, volume: 128)
            field.noise = 64
        }
        injury.tumble(step, pressed: pressed)
        if poll, let damage = injury.takeWound() { field.shakes.append(.damage(damage)) }
        if actionBlend >= 1 {
            actionFrom = nil
            actionUpper = nil
        } else if let origin = injury.thrown?.origin {
            actionFrom = origin
            actionUpper = nil
        }

        guard goesOn else { return }

        player.shove = injury.shove.offset
        injury.shove.offset = .zero
        if injury.pin != nil {
            hold(step, &player, pressed: pressed, collision: collision)
        } else if injured {
            if poll, let forward = injury.staggersForward {
                player.faceInCombat(injury.shove.turned(GroanerMovement.units(player.yaw), forward: forward))
            }
            player.moveDuringInjury(
                step, momentum: injury.momentum, jolt: jolt(step),
                body: injury.body.map { .harry(player.position, thrown: $0) }, actors: group.obstacles,
                collision: collision)
            if injury.landsFall(isGrounded: player.grounded) {
                gasp(at: player.position)
                field.shakes.append(.stumble)
            }
            motorEffects(step, player)
        } else {
            updatePlayer(
                step, &player, controls: controls, stick: stick, heading: heading, running: running,
                collision: collision, demoSeed: demoSeed)
        }

        if let reactionPose, !reacting, !injury.dead { player.recover(from: reactionPose, in: bank) }
        fallFromEdge(&player, collision: collision)
        injury.shove.recoil = player.recoil
        field.random.restoreDemoSeed(demoSeed)
    }

    /// The enemies, and what is left of the shots.
    mutating func tickOthers(_ step: CombatStep, player: TownPlayer, collision: TownCollision) {
        guard step.delta > 0 else { return }

        if goesOn { advanceEnemies(step, player: player, collision: collision) }
        advanceEffects(step, player: player, collision: collision)
    }

    /// Whether the fight continues. A boss does not stop over his body, and neither do the enemies of the story.
    /// Death in a hold does not end it. JACK keeps draining until game over.
    private var goesOn: Bool {
        isStory || !injury.dead || injury.location.isArena
            || injury.pin?.expired(health: injury.health) == false
    }

    private mutating func advanceEnemies(_ step: CombatStep, player: TownPlayer, collision: TownCollision) {
        group.advance(
            EnemyFrame(
                step: step, player: player, collision: collision, difficulty: arms.rules.difficulty,
                armed: arms.phase != .lowered, aiming: arms.tracking, aimTime: arms.aim.time,
                target: arms.aim.target, finisher: finisher, noise: Int(field.noise),
                light: night?.enemyLight ?? light, hasRounds: arms.ammunition.hasRounds(for: carried),
                chest: step.control > 0 && enemies.contains(where: \.aimsAtChest) ? chest(of: player) : nil),
            harry: &injury, field: &field)
    }

    private mutating func beginFrame(_ step: CombatStep, player: TownPlayer, camera: CameraPose?) {
        night?.advance(step, flash: field.effects.fired)
        if let night { arms.rules.aim.dark = night.enemyLight == .dark }
        field.strayShots.advance(step)
        field.effects.beam = nil
        field.effects.starterCord = nil
        field.listener = CombatListener(
            player: player.position,
            camera: camera ?? CameraPose(position: player.position, yaw: player.yaw, pitch: 0))
    }

    /// The power clock of the saw or drill, and its levels.
    ///
    /// Player_LogicUpdate runs it after Player_ReceiveDamage, which gives the weapon its own attack back.
    /// A kick or stomp leaves the levels alone while its attack stands in for the weapon's.
    private mutating func advanceMotor(_ step: CombatStep) {
        guard let cut = arms.gasAttack else { return }

        let attack = finisher?.weaponAttack ?? cut
        guard arms.gas.advance(step.delta, weapon: weapon, attackID: attack.rawValue) else { return }

        if step.control > 0 { engineShake.advance(step.control, weapon: weapon, random: &field.random) }
        field.shakes.append(engineShake.request)
    }

    /// Runs after both sides, including on updates that end early with Harry's death.
    private mutating func advanceEffects(_ step: CombatStep, player: TownPlayer, collision: TownCollision) {
        field.effects.advance(
            step, camera: field.listener.camera, player: player.position, ownerCount: group.enemies.count,
            range: field.effects.hasAcid ? acidRange(player, collision: collision) : nil,
            surface: collision.bloodSurface,
            random: &field.random
        ) { owner in
            owner == -1 ? player.bloodAnchor : group[owner].body.center
        }
        for point in field.effects.splashes { field.play(.cue(.droolDrop), at: point, volume: Self.splashVolume) }
        for stream in field.effects.burns { injury.splash(stream.kind, from: stream.owner) }
    }

    private func acidRange(_ player: TownPlayer, collision: TownCollision) -> AcidRange {
        AcidRange(
            collision: collision, harry: .harry(player.position), camera: CameraView(field.listener.camera),
            light: night.flatMap { lampLevel($0, player: player) })
    }

    /// The light of the map, or of the flashlight on Harry's chest in his current pose.
    private func lampLevel(_ night: NightLight, player: TownPlayer) -> LampLevel? {
        if let lamp = night.lamp { return LampLevel(lamp, environment: night.environment) }

        return pose(of: player).map { pose in
            LampLevel(
                MapLamp(pose: pose, at: origin(of: player), yaw: player.yaw, environment: night.environment),
                environment: night.environment)
        }
    }

    /// The same light at a place, in 1/128. Nil by day.
    func lampLevel(at place: SIMD3<Float>, player: TownPlayer) -> Int? {
        night.flatMap { lampLevel($0, player: player) }?.level(at: CombatSpace.native(place))
    }

    /// The joint of Harry's chest, native Q8.
    private func chest(of player: TownPlayer) -> SIMD3<Int>? {
        pose(of: player).map { $0.torso(at: origin(of: player), yaw: player.yaw) }
            .map { CombatSpace.native($0) &>> 4 }
    }

    /// The head of Harry, for a camera that follows it.
    func head(of player: TownPlayer) -> HeadView? {
        guard let pose = pose(of: player), pose.joints.indices.contains(HeadView.bone) else { return nil }

        let hasBody = fullBody ?? fall != nil
        var head = HeadView(
            BonePlace(pose.joints[HeadView.bone], origin: origin(of: player), yaw: player.yaw),
            motion: hasBody ? nil : player.baseMotion)
        head.falls = hasBody && injury.falls != nil
        return head
    }

    /// How Harry stands or falls, whatever has his body.
    private func pose(of player: TownPlayer) -> CharacterPose? {
        guard let assets = rig.assets else { return nil }

        let action = fullBody ?? fall
        let bank = reacting || injury.dead ? reaction : player.leftReaction
        return assets[weapon].pose(
            hero: assets.hero, locomotion: action ?? player.sample, from: action == nil ? player.previous : actionFrom,
            blend: action == nil ? player.blend : actionBlend, upper: action == nil ? torsoPose : actionUpper,
            weight: 1, pitch: pitch, yaw: twist,
            mapBank: bank.map { assets.bank($0) })
    }

    /// The origin of his skeleton.
    private func origin(of player: TownPlayer) -> SIMD3<Float> {
        player.position + [0, rig.assets?.hero.rootHeight ?? 0, 0]
    }

    // MARK: - Harry in control

    private mutating func updatePlayer(
        _ step: CombatStep, _ player: inout TownPlayer, controls: Set<Control>, stick: PlayerStick,
        heading: MoveHeading?, running: Bool, collision: TownCollision, demoSeed: UInt32?
    ) {
        let actors = group.obstacles
        changeGrip(&player)
        guard isArmed else {
            moveLegs(
                step, &player, controls: controls, stick: stick, heading: heading, running: running,
                collision: collision)
            player.travelInCombat(step, actors: actors, collision: collision)
            field.listener.player = player.position
            return
        }

        if updateFinisher(step, &player, actors: actors, collision: collision) {
            motorEffects(step, player)
            return
        }
        if tryFinish(player) {
            player.moveInCombat(step, actors: actors, collision: collision)
            motorEffects(step, player)
            return
        }

        updateFocus(step, &player, collision: collision)
        let changingGait = player.changingGait
        moveLegs(
            step, &player, controls: controls, stick: stick, heading: heading, running: running,
            collision: collision)

        var raiseTrace: CombatTrace?
        if arms.phase == .raising && arms.aim.target != nil {
            let trace = CombatTrace(enemies: enemies, collision: collision)
            arms.advanceRaise(step, &player, trace: trace, enemies: group)
            raiseTrace = trace
        }
        // Player_CombatStateUpdate accepts an initial raise only after
        // returning to a walking or stationary upper state, outside both links.
        if arms.phase == .lowered && (changingGait || player.motor?.canReady == false) {
            arms.input.trigger.clearHistory()
        } else {
            arms.update(step, player: &player, field: &field)
        }

        let sight = arms.turnToTarget(
            step, &player, controls: controls, collision: collision, raiseTrace: raiseTrace, rig: rig, enemies: group)
        player.travelInCombat(step, actors: actors, collision: collision)
        field.listener.player = player.position
        motorEffects(step, player)

        field.random.restoreDemoSeed(demoSeed)
        arms.attack(step, player, sight: sight, rig: rig, enemies: &group, field: &field)
    }

    /// Picks the enemy for a modern lock and keeps Harry's body on it.
    private mutating func updateFocus(_ step: CombatStep, _ player: inout TownPlayer, collision: TownCollision) {
        guard assist.tracksTargets && arms.input.aim else {
            arms.aim.focus = nil
            return
        }

        var focus = arms.aim.focus ?? TargetFocus()
        focus.update(
            in: TargetFocus.Scene(
                eye: player.position + [0, Self.eyeHeight, 0], yaw: player.yaw, radius: arms.rules.aim.lockRadius,
                trace: CombatTrace(enemies: enemies, collision: collision),
                living: Set(enemies.indices.filter { enemies[$0].healthQ12 > 0 })))
        arms.aim.focus = focus

        guard arms.tracking, let slot = focus.slot else { return }

        player.aim(
            at: enemies[slot].point - player.groundPosition,
            limit: Self.focusTurnRate * Float(step.delta) / 4096)
    }

    private mutating func moveLegs(
        _ step: CombatStep, _ player: inout TownPlayer, controls: Set<Control>, stick: PlayerStick,
        heading: MoveHeading?, running: Bool, collision: TownCollision
    ) {
        // A ready weapon keeps the original controls. They also switch targets and guide the drill.
        // A modern lock steps around its enemy instead.
        let locked =
            isTargetLocked
            ? LockedSteps(controls, stick: stick, heading: heading, facing: player.yaw) : nil
        // Without an enemy, the stick leads Harry as if the weapon were down.
        let ready = isWeaponReady
        let leads = assist.steersFreely && !hasTarget && heading?.stick != .neutral
        let heading = !ready || leads ? heading : nil
        if let heading, !arms.phase.isSwing {
            player.steer(
                toward: heading, seconds: Float(step.delta) / 4096,
                rate: assist.steersFreely && !ready ? TownPlayer.quickSteeringRate : TownPlayer.steeringRate)
        }
        let input = arms.locomotion(controls, steps: heading?.controls(from: controls) ?? locked?.controls)
        var stance = arms.stance(prior: player.locomotion?.weaponTrack)
        stance.promptGait = assist.promptGait
        stance.strafes = locked != nil
        stance.holdsTurn = locked == nil && heading == nil && controls.axis(.right, .left) != 0
        let material = player.floorMaterial, grounded = player.grounded, sample = player.sample
        player.stepInCombat(
            step, controls: input, stick: heading?.legStick ?? locked?.stick ?? stick,
            running: running && !arms.tracking && arms.aim.focus == nil && heading?.backsUp != true, stance: stance,
            health: injury.health,
            contacts: feet.runStepCount, collision: collision)
        arms.follow(player.motor, sample: sample)

        guard let motor = player.motor else { return }

        if motor.skipFirstContact { feet.skipFirstContact() }
        if motor.skipSecondContact { feet.skipSecondContact() }
        let events = feet.advance(
            motor.legs.contact, material: material, wall: motor.wall.material,
            grounded: grounded, in: collision.location, at: player.groundPosition, random: &field.random)
        for event in events {
            field.play(.cue(event.cue), at: field.listener.player, volume: event.gain, pitch: event.pitch)
            field.noise = event.noise
            if event.isStumble { field.shakes.append(.stumble) }
        }
    }

    private mutating func motorEffects(_ step: CombatStep, _ player: TownPlayer) {
        guard let attack = arms.gasAttack else { return }

        let puff = field.effects.emitsExhaust(
            powered: arms.gas.powered, speed: player.motor?.speed ?? 0, control: step.control)
        let pulling =
            fullBody == nil
            && StarterCord.visible(
                attack: attack.rawValue,
                lower: player.sample.frame, upper: arms.upper.frame)
        guard puff || pulling,
            let hands = rig.assets?.motorAnchors(
                weapon, lower: player.sample, upper: torsoPose, action: fullBody,
                position: player.position, heading: player.yaw, pitch: pitch,
                yaw: twist, reaction: reaction)
        else { return }

        if puff { field.effects.exhaust(at: hands.exhaust, weapon: weapon, random: &field.random) }
        if pulling {
            field.effects.starterCord = StarterCord(right: hands.right, left: hands.left, player: player.position)
        }
    }

    // MARK: - Finishing moves

    private mutating func tryFinish(_ player: TownPlayer) -> Bool {
        let trigger = arms.input.trigger, phase = arms.phase
        guard trigger.requested, phase == .lowered || phase == .aiming, player.motor?.canReady != false,
            let move = FinishingMove.select(
                from: player.position, yaw: player.yaw,
                changingGait: player.changingGait,
                aimedGun: !weapon.isMelee && (arms.input.aim || phase == .aiming),
                held: trigger.choice == .hold, enemies: enemies)
        else { return false }
        guard trigger.choice != nil else { return true }

        beginAction(from: player.sample)
        finisher = FinisherPlayback(move, from: player.sample.frame)
        arms.aim.origin = rig.restingFoot(player, weapon)
        return true
    }

    private mutating func updateFinisher(
        _ step: CombatStep, _ player: inout TownPlayer,
        actors: [ActorCylinder], collision: TownCollision
    ) -> Bool {
        guard var action = finisher else { return false }
        if action.released {
            finisher = nil
            player.resumeCombat(from: action.playback.key)
            return false
        }

        let target = group[action.move.slot].body.center
        let foot = arms.aim.origin ?? player.position
        let delta = SIMD2(target.x - foot.x, target.z - foot.z)
        let result = action.advance(
            step, heading: GroanerMovement.units(player.yaw),
            bearing: GroanerMovement.units(delta.yaw))
        finisher = action
        player.faceInCombat(result.yaw)
        player.moveInCombat(step, actors: actors, collision: collision)
        field.listener.player = player.position
        let line = rig.foot(player, action.footPose, weapon: weapon)
        arms.aim.origin = line.hand
        guard let offset = result.offset else { return true }

        // The lock supplies the turn target. Combat_MeleeHitCheck still
        // tests every live slot, including standing actors crossing the foot.
        let trace = CombatTrace(enemies: enemies, collision: collision)
        if let hit = arms.action.sweep.finish(
            action.strike, offset: offset, player: player.position, line: line, trace: trace)
        {
            arms.land(
                hit, of: action.strike, heading: player.yaw, trace: trace, enemies: &group, field: &field)
        }
        return true
    }

    // MARK: - Injury and the hold

    /// Harry's update while an enemy holds him. Weapons and movement wait until he is up.
    private mutating func hold(
        _ step: CombatStep, _ player: inout TownPlayer, pressed: Bool,
        collision: TownCollision
    ) {
        guard let slot = captor, let holder = group.holder(in: slot) else { return }

        let point = CombatSpace.native(player.position)
        var placement = PlayerPin.Placement(point: [point.x, point.z], yaw: GroanerMovement.units(player.yaw))
        let outcome = injury.struggle(
            step, captor: holder.captor(of: placement), placement: &placement, pressed: pressed)
        if outcome.stopsCaptor { group.stopHolder(in: slot) }

        // Each row of the hold links from the pose that the previous one left.
        if let pin = injury.pin, !pin.playback.active, let origin = pin.origin {
            actionFrom = origin
            actionUpper = nil
        }
        if injury.pin == nil { captor = nil }

        player.movePinned(
            step, to: placement, body: injury.pin?.body ?? .standing,
            actors: group.obstacles, collision: collision)
        field.listener.player = player.position
    }

    /// An enemy hit is consumed on the next player update. Only the first
    /// damage tick starts the hurt cue and resets the noise envelope. In a
    /// hold only the catch interrupts Harry, the drain leaves his pose alone.
    private mutating func receiveDamage(player: inout TownPlayer, collision: TownCollision) -> Bool {
        receiveBlow(player: &player, collision: collision)
        stumble(player: &player, collision: collision)
        if injury.isGripped { field.shakes.append(.rumble) }
        // An enemy that has caught him by the attack of another one drains him with no attack of its own.
        let slot = injury.attacker ?? captor
        guard slot != nil || injury.pending != 0 || injury.thrown != nil else { return false }

        let wasThrown = injury.thrown != nil, wasStumbling = injury.isUnhurt
        let linking = (injury.pin?.playback ?? (wasThrown ? injury.animation : nil))?.active == false
        let from = linking ? nil : fullBody ?? player.sample
        let heading = slot.map { (injury.pendingHeading ?? group[$0].facing) - GroanerMovement.units(player.yaw) } ?? 0
        let free = injury.pin == nil || injury.pin?.stage == .rising
        let first = injury.receive(heading: heading, changingGait: player.changingGait)
        let caught = free && injury.pin.map { $0.stage != .rising } == true
        captor = injury.pin == nil ? nil : caught ? slot : captor ?? slot

        // Once he is thrown down, only death takes him out of that. A blow while he stumbles makes him cry, no more.
        let isMoved = wasThrown ? injury.thrown == nil : first && !wasStumbling || injury.dead
        if caught || (injury.pin == nil && isMoved) {
            arms.input.dropAim()
            if injury.dead { arms.gas = GasWeapon() } else { arms.gas.interrupt() }
            beginAction(from: from)
            player.startInjury(momentum: injury.momentum, collision: collision)
        }

        guard first else { return false }

        field.play(.cue(injury.hurtSound), at: player.position, volume: 32)
        return true
    }

    /// How far the blow that has just made him react shifts him.
    private mutating func jolt(_ step: CombatStep) -> SIMD2<Int> {
        let jolt = injury.takeJolt(isPoll: step.control > 0)
        return rig.assets.map { jolt.offset(angle: $0.angle) } ?? .zero
    }

    /// The body of a boss has pushed him out of what he was doing.
    private mutating func receiveBlow(player: inout TownPlayer, collision: TownCollision) {
        let from = fullBody ?? player.sample
        guard injury.receiveBlow(changingGait: player.changingGait) else { return }

        if injury.dead { arms.gas = GasWeapon() } else { arms.gas.interrupt() }
        beginAction(from: from)
        player.startInjury(momentum: injury.momentum, collision: collision)
        if injury.isSwallowed { field.voiceCommand = PlayerInjury.swallowedVoice }
    }

    /// The floor has jerked under him.
    private mutating func stumble(player: inout TownPlayer, collision: TownCollision) {
        guard injury.isTripping else { return }

        let from = fullBody ?? player.sample
        injury.stumble()
        captor = nil
        arms.gas.interrupt()
        beginAction(from: from)
        player.startInjury(momentum: injury.momentum, collision: collision)
    }

    /// Player_PositionUpdate. The floor is far under his feet now, whatever he was doing.
    private mutating func fallFromEdge(_ player: inout TownPlayer, collision: TownCollision) {
        guard !injury.dead, injury.falls == nil else { return }

        let side: PlayerFall, momentum: InjuryMomentum
        if player.motor?.missesGround == true {
            (side, momentum) = (.backward, .missedJump)
        } else if let edge = player.edge, !player.changingGait, edge == .forward || player.motor?.state != .jumpBack {
            (side, momentum) = (edge, .edge(edge))
        } else {
            return
        }

        arms.gas.interrupt()
        beginAction(from: fullBody ?? player.sample)
        captor = nil
        injury.fall(side, momentum: momentum)
        player.startInjury(momentum: momentum, collision: collision)
    }

    /// Harry stays where he has fallen.
    private mutating func dieOfFall(_ player: inout TownPlayer, collision: TownCollision) {
        beginAction(from: fullBody)
        injury.dieOfFall()
        arms.gas = GasWeapon()
        player.startInjury(momentum: injury.momentum, collision: collision)
    }

    /// Takes the whole body from the weapon and any finishing move. Without
    /// a pose it goes on blending from the previous one.
    private mutating func beginAction(from pose: PoseSample?) {
        if let pose {
            actionFrom = pose
            actionUpper = torsoPose
        }
        arms.interrupt()
        finisher = nil
    }

    // MARK: - Story

    /// Player_FallBackward. Something throws Harry on his back.
    mutating func throwDown(_ player: inout TownPlayer, collision: TownCollision) {
        beginAction(from: player.sample)
        injury.fall()
        player.startInjury(momentum: injury.momentum, collision: collision)
    }

    /// Sfx_HarryFallGasp.
    private mutating func gasp(at point: SIMD3<Float>) {
        field.play(.cue(.gasp), at: point, volume: Self.gaspVolume)
        field.noise = Self.gaspNoise
    }

    /// What a save keeps of Harry.
    var condition: StoryCondition {
        StoryCondition(
            health: injury.health, healing: injury.healing, weapons: carried, weaponInHand: isArmed ? weapon : nil,
            ammunition: arms.ammunition, isFlashlightOn: isFlashlightOn)
    }

    /// Player_IsAttacking
    var isAttacking: Bool {
        finisher != nil || ![.lowered, .raising, .aiming, .switching, .lowering].contains(arms.phase)
    }

    /// Inventory_ExitAnimFixes: what Harry has done in the inventory.
    mutating func resume(with condition: StoryCondition, player: inout TownPlayer) {
        injury.recover(to: condition.health, healing: condition.healing)
        arms.ammunition = condition.ammunition
        isFlashlightOn = condition.isFlashlightOn
        nextGrip = nil
        let hasChanged = condition.weaponInHand != (isArmed ? weapon : nil)
        if hasChanged {
            arms.interrupt()
            player.releaseWeapon()
            isArmed = condition.weaponInHand != nil
            condition.weaponInHand.map { arms.hold($0) }
        }
        guard !injury.reacting, injury.pin == nil, hasChanged || arms.phase == .lowered else { return }

        player.standStill()
    }

    /// Harry finds a weapon. A second one of its kind is of no use to him.
    ///
    /// - Parameter rounds: How many are in a gun.
    mutating func carry(_ weapon: Weapon, rounds: Int = 0) {
        guard !carried.contains(weapon) else { return }

        arms.ammunition.load(weapon, with: rounds)

        carried.append(weapon)
        carried.sort { $0.rawValue < $1.rawValue }
    }

    mutating func add(_ enemy: any CombatEnemy) { group.add(enemy) }

    /// Harry has come into another room, where only empty slots wait for him.
    mutating func empty(slots: Int) {
        group = CombatEnemyGroup([any CombatEnemy](repeating: AbsentEnemy(), count: slots))
        captor = nil
    }

    /// The map has another light from now on.
    ///
    /// - Parameters:
    ///   - lamp: What the map has instead of the flashlight.
    ///   - isPutOut: Whether the map switches the flashlight off.
    mutating func light(by lights: (off: LightPreset, on: LightPreset), lamp: MapLamp?, isPutOut: Bool) {
        let off = lights.off.environment, on = lights.on.environment
        light = !lights.on.allowsFlashlight ? .day : off.isDark ? .dark : .lamp
        if isPutOut { isFlashlightOn = false }
        guard lights.on.hasLamp else {
            keepsFlashlightOn = isFlashlightOn
            night = nil
            return
        }

        if night == nil { night = NightLight(isOn: keepsFlashlightOn, off: off, on: on) }
        night = night?.changed(to: off, on, lamp: lamp?.shining(in: on))
    }

    /// A new enemy takes its numbers from the generator of the others.
    mutating func admit(in slot: Int, _ make: (inout CombatRandom) -> (any CombatEnemy)?) {
        if let enemy = make(&field.random) { put(enemy, in: slot) }
    }

    /// Another enemy, or none, takes a slot.
    mutating func put(_ enemy: any CombatEnemy, in slot: Int) { group.put(enemy, in: slot) }

    /// The slots of birds that have called for help.
    mutating func takeCallers() -> [Int] { group.takeCallers() }

    /// A scene directs the first enemy of a kind.
    mutating func direct<Enemy: CombatEnemy>(_ kind: Enemy.Type, _ change: (inout Enemy) -> Void) {
        group.direct(kind, change)
    }

    /// The same for the enemy in a slot.
    mutating func direct<Enemy: CombatEnemy>(_ kind: Enemy.Type, in slot: Int, _ change: (inout Enemy) -> Void) {
        group.direct(kind, in: slot, change)
    }

    /// A scene adds effects and sounds of its own.
    mutating func affect(_ change: (inout CombatField) -> Void) { change(&field) }

    /// Sd_SfxStop for a lasting sound of an enemy.
    mutating func silence(_ cue: CombatCue) { field.stopLoop(cue) }

    /// Lets go of the buttons and lowers the weapon while a scene has Harry. He keeps it in his hands.
    mutating func standDown() {
        guard injury.animation == nil && injury.pin == nil else { return }

        arms.interrupt()
        arms.releaseInput()
        finisher = nil
    }

    /// Player_ControlUnfreeze. Nothing that has reached him in an event counts.
    mutating func standReady() {
        injury.dropContact()
    }

    /// A scene cuts to another place. Harry stands, and func_8005E70C clears the blood and the smoke.
    mutating func clearForScene() {
        raiseHarry()
        clearBlood()
    }

    mutating func clearBlood() { field.effects.clearBlood() }

    /// Player_ControlFreeze and func_8007FD4C. Whatever Harry goes through ends.
    mutating func raiseHarry() {
        injury.stand()
        standDown()
    }

    /// Game_GasWeaponSfxUpdate with the command to reset. The motor stops at once.
    mutating func muteMotor() { arms.gas = GasWeapon() }

    /// A scene takes the flashlight from Harry's chest.
    ///
    /// - Parameters:
    ///   - preset: The light of the world that goes with it. Nil for that of the map.
    ///   - hasFlare: Whether it still shines into the camera there.
    mutating func moveLight(
        to point: SIMD3<Float>, direction: SIMD3<Float>, intensity: Int, preset: LightPreset? = nil,
        hasFlare: Bool = false
    ) {
        night = night?.moved(to: (point, direction, intensity), under: preset, hasFlare: hasFlare)
    }

    /// Game_FlashlightAttribsSet
    mutating func returnLight() { night = night?.moved(to: nil) }

    /// The enemies and what they have done go on while a scene has Harry.
    mutating func tickEnemies(
        _ step: CombatStep, player: TownPlayer, collision: TownCollision, camera: CameraPose, demoSeed: UInt32? = nil
    ) {
        guard step.delta > 0 else { return }

        beginFrame(step, player: player, camera: camera)
        injury.heal(delta: step.delta)
        field.noise >>= 1
        field.random.restoreDemoSeed(demoSeed)
        advanceEnemies(step, player: player, collision: collision)
        advanceEffects(step, player: player, collision: collision)
    }

    /// Sfx_WithFlagsPlay with SfxFlag_Mono and SfxFlag_NoDistAtten. A sound of two tones brings its echo along.
    mutating func hum(_ cue: CombatCue) {
        for cue in [cue, cue.echo].compactMap({ $0 }) {
            hums.append(
                CombatLoop(cue: cue, mix: CombatMix(attenuation: 0, trim: CombatSound.Sample.cue(cue).trim)))
        }
    }

    /// Sd_SfxStop
    mutating func hush(_ cue: CombatCue) { hums.removeAll { $0.cue == cue || $0.cue == cue.echo } }

    mutating func hushAll() { hums = [] }

    /// The fire of the last scene, on the frames of the original.
    ///
    /// - Parameters:
    ///   - order: What the scene asks for. Nil once nothing new comes.
    ///   - project: Where a point is on the screen, in pixels from its middle. Native Q8
    mutating func tickFires(
        _ step: CombatStep, order: FallingFires.Order?, project: (SIMD3<Int>) -> SIMD2<Int>, collision: TownCollision
    ) {
        guard step.control > 0, var fires else { return }

        fires.advance(step.control, order: order, random: &field.random, project: project) {
            collision.bloodSurface($0).height
        }
        for sound in fires.sounds {
            field.play(.cue(sound.cue), at: CombatSpace.world(sound.place), volume: sound.volume)
        }
        self.fires = fires
    }

    /// The weapon in his hands again puts it away.
    private mutating func choose(_ weapon: Weapon) {
        nextGrip = isArmed && weapon == self.weapon ? .empty : .weapon(weapon)
    }

    private mutating func cycleGrip(by step: Int) {
        let grips = [Grip.empty] + carried.map(Grip.weapon)
        let current = nextGrip ?? (isArmed ? .weapon(weapon) : .empty)
        let index = grips.firstIndex(of: current) ?? 0
        nextGrip = grips[(index + step + grips.count) % grips.count]
    }

    /// The inventory of the original opens only while Harry is not at work with his weapon.
    private mutating func changeGrip(_ player: inout TownPlayer) {
        guard let grip = nextGrip, finisher == nil, [.lowered, .lowering, .aiming].contains(arms.phase) else { return }

        nextGrip = nil
        arms.interrupt()
        player.releaseWeapon()
        switch grip {
        case .empty: isArmed = false
        case .weapon(let weapon):
            arms.hold(weapon)
            isArmed = true
        }
    }
}
