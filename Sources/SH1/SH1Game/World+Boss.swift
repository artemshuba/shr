import SH1Assets
import SHCore
import simd

/// The bosses in the story. SHR runs a fight, and the functions of the map have the boss in the scenes around it.
extension World {
    /// EventFlag_130 and 131: the Split Head may come at Harry, and it has died.
    private static let splitHeadFlags = (begins: 130, ends: 131)
    /// EventFlag_455: the merry-go-round turns under Cybil.
    private static let rideFlag = 455
    /// Chara_EndingDahlia
    private static let endingDahlia = 31
    /// The row of a boss that a scene has brought.
    private static let sceneRow = 0
    /// What SHR turns itself during the fight on the merry-go-round.
    private static let turningModels = Set(
        [
            MapProp.Kind.outerHorse, .innerHorse, .carouselWall, .carouselStripes, .carouselGate, .carouselFence,
            .carouselColumn,
        ].flatMap(\.models))

    /// Whether SHR runs the fight on the merry-go-round.
    var ridesCarousel: Bool { visit != nil && carousel != nil }

    /// What the functions of the map see of Cybil during the fight.
    var carouselRider: CarouselRider? {
        guard ridesCarousel, let control = fightingCybil?.control else { return nil }

        return CarouselRider(isRacing: control.phase == .hands, rides: control.isRiding, horse: control.horse)
    }

    /// The boss as the music hears it while a scene has it.
    var stagedBoss: MusicScene.Boss? {
        guard let actor = visit?.program.actors.first(where: { StagedEnemy(rawValue: $0.character) != nil }) else {
            return nil
        }

        return MusicScene.Boss(health: actor.health, height: CombatSpace.native(actor.position).y)
    }

    private var fightingCybil: MonsterCybil? {
        encounter?.scene.enemies.lazy.compactMap { $0 as? MonsterCybil }.first
    }

    /// Without what turns during the fight, which ``movingParts`` has then.
    func standing(_ objects: [PlacedObject]) -> [PlacedObject] {
        ridesCarousel ? objects.filter { !Self.turningModels.contains($0.model) } : objects
    }

    // MARK: - Each picture

    mutating func directBosses() {
        guard encounter != nil, visit != nil else { return }

        directSplitHead()
        if case .program = script {} else { beginFights() }
        endFights()
        followCarousel()
        followLastFight()
        followLastRoom()
        leaveFloor()
    }

    private mutating func directSplitHead() {
        guard let boss = encounter?.scene.enemies.lazy.compactMap({ $0 as? SplitHead }).first else { return }

        if boss.isWaiting && events.flags.contains(Self.splitHeadFlags.begins) {
            encounter?.scene.direct(SplitHead.self) { $0.isWaiting = false }
        }
        if boss.control.hasCried { events.setFlag(Self.splitHeadFlags.ends) }
    }

    /// The scene is over, and the boss is free.
    private mutating func beginFights() {
        let flags = events.flags
        for actor in visit?.program.actors ?? [] {
            guard let kind = StagedEnemy(rawValue: actor.character), kind.fights(flags), let combatAssets,
                let slot = visit?.takeBack(actor, row: Self.sceneRow)
            else { continue }

            var boss = visit?.restingBoss ?? makeBoss(kind, from: actor, assets: combatAssets)
            if visit?.restingBoss != nil { boss.goOn(from: actor) }
            if var cybil = boss as? MonsterCybil {
                cybil.align(to: carouselAngle)
                boss = cybil
            }
            visit?.restingBoss = nil
            encounter?.scene.put(boss, in: slot)
        }
    }

    private func makeBoss(_ kind: StagedEnemy, from actor: ProgramActor, assets: CombatAssets) -> any SceneBoss {
        switch kind {
        case .floatstinger: Floatstinger(difficulty: difficulty, assets: assets.floatstinger)
        case .twinfeeler:
            Twinfeeler(
                before: CombatSpace.native(player.position), assets: assets.twinfeeler,
                ground: encounter?.scene.effects.ground ?? TwinfeelerGround())
        case .monsterCybil: MonsterCybil(assets: assets.monsterCybil)
        case .incubus: wakeIncubus(actor, assets: assets.incubus)
        case .monsterIncubator: wakeIncubator(actor, assets: assets.monsterIncubator)
        }
    }

    /// The boss has lost, or a scene divides the fight. The row of the scene waits for the flag.
    private mutating func endFights() {
        for (slot, enemy) in (encounter?.scene.enemies ?? []).enumerated() {
            guard let boss = enemy as? any SceneBoss else { continue }

            let kind = type(of: boss).staged
            guard boss.awaitsScene || kind.isSaved(events.flags) else { continue }

            if boss.awaitsScene { events.setFlag(kind.endFlag(isHalfway: boss.isAlive)) }
            visit?.restingBoss = boss.isAlive ? boss : nil
            encounter?.scene.put(AbsentEnemy(), in: slot)
            encounter?.scene.injury.isImmune = false
            stage(boss, as: kind, slot: slot)
        }
    }

    private mutating func stage(_ boss: any SceneBoss, as kind: StagedEnemy, slot: Int) {
        let spawn = EnemySpawn(
            row: visit?.spawner.row(in: slot) ?? Self.sceneRow, character: kind.rawValue, position: boss.point,
            yaw: Float(boss.facing) * .pi / 2048, start: kind.start(isBeaten: !boss.isAlive), difficulty: 0)
        var state = programState(raw: visit?.frame ?? 0)
        let actor = visit?.program.stage(
            kind, as: spawn, height: boss.position.y, health: max(boss.healthQ12, 0), &state)
        visit?.brought[slot] = actor
    }

    // MARK: - The last room

    /// The scene before the fight has let it go: func_800DFB74.
    private func wakeIncubator(_ actor: ProgramActor, assets: MonsterIncubatorAssets) -> MonsterIncubator {
        MonsterIncubator(
            at: CombatSpace.native(actor.position), yaw: actor.yaw, difficulty: difficulty,
            harry: CombatSpace.native(player.position), assets: assets)
    }

    /// The same for the Incubus: func_800DD9D4. Its wings beat on.
    private func wakeIncubus(_ actor: ProgramActor, assets: IncubusAssets) -> Incubus {
        var incubus = Incubus(
            at: CombatSpace.native(actor.position), yaw: actor.yaw, difficulty: difficulty,
            harry: CombatSpace.native(player.position), assets: assets)
        incubus.fly(on: actor.pose)
        return incubus
    }

    /// The far view exists only during the fight. The scene afterwards belongs to the map.
    private mutating func followLastFight() {
        guard let boss = lastBoss else {
            lastFight = nil
            return
        }

        if lastFight == nil { lastFight = LastFight(boss) }
    }

    /// What the functions of the last room draw. SHR has the lightning of a fight itself.
    private mutating func followLastRoom() {
        guard map.location == .nowhere, let effects = visit?.program.effects else { return }

        let staged = lastBoss == nil ? LightningPicture(effects) : nil
        encounter?.scene.halo = effects.halo.map { HaloCone($0) }
        encounter?.scene.staged = staged
    }

    /// How the last picture shines through this one.
    package var afterimage: Afterimage? { visit?.program.effects.afterimage }

    /// Whether a scene shows its picture out of focus.
    package var isSoft: Bool { visit?.program.effects.isSoft == true }

    /// Whether snow falls around Harry as he runs away in the last scene.
    var snowsInLastRoom: Bool { visit?.program.effects.snows == true }

    /// The bones that the functions of the last room ask for.
    func writeLastBones(to state: inout ProgramState) {
        guard map.location == .nowhere, let visit else { return }

        if let fighter = encounter?.scene.enemies.lazy.compactMap({ $0 as? MonsterIncubator }).first {
            state.bossChest = BonePlace(
                axes: matrix_identity_float3x3, position: SIMD3<Float>(fighter.chest) / 4096)
        } else if let boss = lastFigure(StagedEnemy.monsterIncubator.rawValue) {
            state.bossChest = boss.bone(MonsterIncubator.chestJoint)
        }
        if let victim = lastFigure(Self.endingDahlia) { state.victimBones = victim.bones }

        func lastFigure(_ character: Int) -> StoryFigure? {
            visit.program.actors.first { $0.character == character }.flatMap { actor in
                visit.story.actor(character).map { StoryFigure(actor, model: $0) }
            }
        }
    }

    private var lastBoss: LastFight.Boss? {
        let enemies = encounter?.scene.enemies ?? []
        if enemies.contains(where: { $0 is MonsterIncubator }) { return .incubator }
        return enemies.contains { $0 is Incubus } ? .incubus : nil
    }

    // MARK: - The merry-go-round

    private var carouselAngle: Int {
        let wall = MapProp.Kind.carouselWall.models
        return visit?.surroundings.objects.first { wall.contains($0.model) }.map { Int($0.turn.y) } ?? 0
    }

    private mutating func followCarousel() {
        guard let cybil = fightingCybil else {
            carousel = nil
            return
        }

        if carousel == nil { carousel = CarouselFight() }
        if cybil.ride.speed != 0 { events.setFlag(Self.rideFlag) } else { events.clearFlag(Self.rideFlag) }
    }
}
