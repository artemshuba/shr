import SH1Assets

/// Places the enemies of a practice preset around Harry.
///
/// Slots are created in order, and `random.actor` names the slot of each draw.
struct EncounterSpawner {
    /// Q12 metres in front of Harry.
    private static let near = 8192
    private static let far = 12288
    /// How high above Harry a flying Air Screamer starts, Q12 metres.
    private static let flightHeight = 6553
    /// Half the distance between the two actors of a pair, Q12 metres.
    private static let pairSpread = 3072
    /// Where MAP1_S05 puts its boss, 19.72 and -13.1 in Q12 metres.
    private static let splitHeadPlace = SIMD3(80773, 0, -53657)

    /// Where LAST5.DMS puts the Incubator when the scene before the fight ends, 139.7 and -99.8 in Q12 metres.
    private static let incubatorPlace = SIMD3(572211, 0, -408781)
    /// Where LAST3.DMS leaves the Incubus with its last picture, 670.
    private static let incubusPlace = SIMD3(572208, 0, -411072)

    let rules: CombatRules
    let form: GroanerForm
    let collision: TownCollision

    /// Presets other than the Groaners need disc assets and Harry's position.
    func spawn(
        assets: CombatAssets?, player: TownPlayer?, points: [SIMD2<Float>], stats: GroanerStats?,
        random: inout CombatRandom
    ) -> [any CombatEnemy] {
        defer { random.actor = nil }
        guard let assets, let player else { return groaners(at: points, stats: stats, random: &random) }

        return switch rules.opponents {
        case .groaners: groaners(at: points, stats: stats, random: &random)
        case .ground: airScreamer(.standBite, before: player, assets: assets, random: &random)
        case .hover: airScreamer(.hoverBite, before: player, assets: assets, random: &random)
        case .glide: airScreamer(.scratch, before: player, assets: assets, random: &random)
        case .scratcherCeiling: scratcher(overhead: true, before: player, assets: assets, random: &random)
        case .scratcherGround: scratcher(overhead: false, before: player, assets: assets, random: &random)
        case .creepers:
            pair(before: player, random: &random) { point, yaw, stream in
                Creeper(at: point, yaw: yaw, difficulty: rules.difficulty, assets: assets.creeper, random: &stream)
            }
        case .rompers:
            pair(before: player, random: &random) { point, yaw, stream in
                Romper(at: point, yaw: yaw, difficulty: rules.difficulty, assets: assets.romper, random: &stream)
            }
        case .stalkers:
            stalkers(assets.stalker, before: player, random: &random)
        case .mumblers:
            stalkers(assets.mumbler, before: player, random: &random)
        case .wormheads: wormheads(before: player, assets: assets, random: &random)
        case .nightFlutter:
            airScreamer(.hoverBite, species: .nightFlutter, before: player, assets: assets, random: &random)
        case .nurses: nurses(assets.nurse, before: player, random: &random)
        case .doctor: doctor(assets.doctor, before: player)
        case .larvalStalkers:
            pair(before: player, random: &random) { point, yaw, _ in
                LarvalStalker(
                    at: point, yaw: yaw, player: CombatSpace.native(player.position), assets: assets.larvalStalker)
            }
        case .bloodsuckers: bloodsuckers(.hungry, before: player, assets: assets.bloodsucker)
        case .bloodPack: bloodsuckers(.bloodPack, before: player, assets: assets.bloodsucker)
        case .fedBloodsuckers: bloodsuckers(.fed, before: player, assets: assets.bloodsucker)
        case .splitHead: splitHead(before: player, assets: assets.splitHead)
        case .twinfeeler: [Twinfeeler(before: CombatSpace.native(player.position), assets: assets.twinfeeler)]
        case .floatstinger: [Floatstinger(difficulty: rules.difficulty, assets: assets.floatstinger)]
        case .monsterCybil: [MonsterCybil(assets: assets.monsterCybil)]
        case .monsterIncubator: monsterIncubator(before: player, assets: assets.monsterIncubator)
        case .incubus: incubus(before: player, assets: assets.incubus)
        }
    }

    /// Both maps with Wormheads spawn all of them with step 3, often two at a time.
    private func wormheads(
        before player: TownPlayer, assets: CombatAssets, random: inout CombatRandom
    ) -> [any CombatEnemy] {
        let form = GroanerForm(assets, map: .map4S02)
        return pair(before: player, random: &random) { point, yaw, stream in
            let spot = CombatSpace.world(point)
            return Groaner(
                [spot.x, spot.z], yaw: yaw, collision: collision,
                stats: GroanerStats(random: &stream, rules: rules, map: form.map), spawn: .patrol, form: form)
        }
    }

    /// MAP7_S02 spawns all of its fighting Stalkers with step 3, and the school most of its Mumblers.
    private func stalkers(
        _ kind: StalkerAssets, before player: TownPlayer, random: inout CombatRandom
    ) -> [any CombatEnemy] {
        pair(before: player, random: &random) { point, yaw, _ in
            Stalker(at: point, yaw: yaw, spawn: .hunting, difficulty: rules.difficulty, assets: kind)
        }
    }

    /// The hospital's Nurses mostly come with steps 1 through 9, which cover every head and every colour. Two of
    /// them make the first one grab, and different colours show two kinds.
    private func nurses(
        _ kind: PuppetAssets, before player: TownPlayer, random: inout CombatRandom
    ) -> [any CombatEnemy] {
        let looks = [PuppetLook(head: 0, palette: 0), PuppetLook(head: 1, palette: 1)]
        return pair(before: player, random: &random) { point, yaw, stream in
            Puppet(
                at: point, yaw: yaw, spawn: .wandering, look: looks[stream.actor ?? 0], difficulty: rules.difficulty,
                assets: kind)
        }
    }

    /// The hospital never has more than one Doctor at a time.
    private func doctor(_ kind: PuppetAssets, before player: TownPlayer) -> [any CombatEnemy] {
        let yaw = GroanerMovement.units(player.yaw)
        var point = CombatSpace.native(player.position) &+ AirField.offset(Self.far, yaw)
        point.y = collision.streetSurface([point.x, point.z]).height
        return [
            Puppet(
                at: point, yaw: (yaw + 2048) & 4095, spawn: .wandering, look: PuppetLook(head: 0, palette: 0),
                difficulty: rules.difficulty, assets: kind)
        ]
    }

    /// MAP3_S03 puts all three worms on one spot, with steps 18, 19 and 20.
    private func bloodsuckers(
        _ spawn: BloodsuckerSpawn, before player: TownPlayer, assets: BloodsuckerAssets
    ) -> [any CombatEnemy] {
        let yaw = GroanerMovement.units(player.yaw)
        var point = CombatSpace.native(player.position) &+ AirField.offset(Self.far, yaw)
        point.y = collision.streetSurface([point.x, point.z]).height
        return (0..<3).map { Bloodsucker($0, spawn: spawn, at: point, yaw: (yaw + 2048) & 4095, assets: assets) }
    }

    /// The one place in MAP1_S05 where the boss waits. The scene that brings Harry in belongs to the story.
    private func splitHead(before player: TownPlayer, assets: SplitHeadAssets) -> [any CombatEnemy] {
        var point = Self.splitHeadPlace
        point.y = collision.streetSurface([point.x, point.z]).height
        return [
            SplitHead(at: point, yaw: 2048, player: CombatSpace.native(player.position), assets: assets)
        ]
    }

    /// The scene before the fight belongs to the story, so the boss is awake at once.
    private func monsterIncubator(
        before player: TownPlayer, assets: MonsterIncubatorAssets
    ) -> [any CombatEnemy] {
        [
            MonsterIncubator(
                at: Self.incubatorPlace, yaw: 2048, difficulty: rules.difficulty,
                harry: CombatSpace.native(player.position), assets: assets)
        ]
    }

    /// The same holds for the other boss of the room.
    private func incubus(before player: TownPlayer, assets: IncubusAssets) -> [any CombatEnemy] {
        [
            Incubus(
                at: Self.incubusPlace, yaw: 2048, difficulty: rules.difficulty,
                harry: CombatSpace.native(player.position), assets: assets)
        ]
    }

    private func groaners(
        at points: [SIMD2<Float>], stats: GroanerStats?, random: inout CombatRandom
    ) -> [any CombatEnemy] {
        points.enumerated().map { slot, point in
            random.actor = slot
            return Groaner(
                point, collision: collision, stats: stats ?? GroanerStats(random: &random, rules: rules), form: form)
        }
    }

    private func airScreamer(
        _ approach: AirAttack, species: AirSpecies = .airScreamer, before player: TownPlayer, assets: CombatAssets,
        random: inout CombatRandom
    ) -> [any CombatEnemy] {
        let field = AirField(player, collision: collision, assets: assets, difficulty: rules.difficulty)
        var point = field.player &+ AirField.offset(approach == .scratch ? Self.far : Self.near, field.yaw)
        point.y = approach == .standBite ? field.floor(point) : field.player.y - Self.flightHeight
        random.actor = 0
        return [
            AirScreamer(
                approach, species: species, at: point, yaw: (field.yaw + 2048) & 4095, field: field, assets: assets,
                random: &random)
        ]
    }

    private func scratcher(
        overhead: Bool, before player: TownPlayer, assets: CombatAssets, random: inout CombatRandom
    ) -> [any CombatEnemy] {
        let yaw = GroanerMovement.units(player.yaw)
        let point = CombatSpace.native(player.position) &+ AirField.offset(Self.near, yaw)
        random.actor = 0
        return [
            HangedScratcher(
                overhead: overhead, at: point, yaw: (yaw + 2048) & 4095, difficulty: rules.difficulty,
                assets: assets.scratcher, random: &random)
        ]
    }

    /// Two actors 3 m ahead and 0.75 m to each side, facing Harry. MAP5_S00
    /// uses step 3 for the first two Creepers, so both can call and reply.
    private func pair(
        before player: TownPlayer, random: inout CombatRandom,
        create: (SIMD3<Int>, Int, inout CombatRandom) -> any CombatEnemy
    ) -> [any CombatEnemy] {
        let yaw = GroanerMovement.units(player.yaw)
        let origin = CombatSpace.native(player.position)
        let middle = origin &+ AirField.offset(Self.far, yaw)
        return [Self.pairSpread, -Self.pairSpread].enumerated().map { slot, side in
            var point = middle &+ AirField.offset(side, yaw + 1024)
            point.y = collision.streetSurface([point.x, point.z]).height
            let facing = EnemyBearing(origin &- point, yaw: 0).heading
            random.actor = slot
            return create(point, facing, &random)
        }
    }
}
