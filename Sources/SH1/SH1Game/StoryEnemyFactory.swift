import SH1Assets

/// Makes the enemies that the rows of a map ask for. A row names a character and the step that it begins with.
struct StoryEnemyFactory {
    /// `e_CharaId`
    private enum Character: Int {
        case airScreamer = 2, nightFlutter, groaner, wormhead, larvalStalker, stalker, greyChild, mumbler,
            hangedScratcher
        case creeper, romper
        case splitHead = 14
        case puppetNurse = 16
        case puppetDoctor = 18
        case bloodsucker = 21
    }

    private static let ceilings: [MapName: ScratcherCeiling] = [MapName(5, 0): .sewer, MapName(6, 3): .lowerSewer]

    let assets: CombatAssets
    let map: MapName
    let collision: TownCollision
    let player: TownPlayer
    let difficulty: CombatDifficulty
    /// EventFlag_134. The Groaners of the first streets become faster.
    let isLaterTown: Bool
    /// EventFlag_130. The scene before the fight with the Split Head is over.
    let hasMetSplitHead: Bool
    /// EventFlag_250. The worms of the storeroom have had their blood.
    let hasFedWorms: Bool

    /// Whether SHR has the enemy, and knows how it begins.
    static func canMake(_ spawn: EnemySpawn) -> Bool {
        guard let character = Character(rawValue: spawn.character) else { return false }

        return switch character {
        case .airScreamer, .nightFlutter: AirSpawn(step: spawn.start) != nil
        case .groaner, .wormhead, .romper, .larvalStalker, .splitHead: true
        case .creeper: CreeperControl.steps.contains(spawn.start)
        case .stalker, .greyChild, .mumbler: StalkerControl.Spawn(step: spawn.start) != nil
        case .hangedScratcher: ScratcherSpawn(step: spawn.start) != nil
        case .puppetNurse, .puppetDoctor: PuppetControl.Spawn(step: spawn.start) != nil
        case .bloodsucker: Bloodsucker.steps.contains(spawn.start)
        }
    }

    func make(_ spawn: EnemySpawn, random: inout CombatRandom) -> (any CombatEnemy)? {
        guard Self.canMake(spawn), let character = Character(rawValue: spawn.character) else { return nil }

        var point = CombatSpace.native([spawn.position.x, 0, spawn.position.y])
        point.y = collision.streetSurface([point.x, point.z]).height
        let yaw = GroanerMovement.units(spawn.yaw)

        switch character {
        case .airScreamer, .nightFlutter:
            let field = AirField(player, collision: collision, assets: assets, difficulty: difficulty)
            return AirSpawn(step: spawn.start).map {
                AirScreamer(
                    $0, row: spawn.row, species: character == .airScreamer ? .airScreamer : .nightFlutter, at: point,
                    yaw: yaw, field: field, assets: assets, random: &random)
            }
        case .groaner, .wormhead: return groaner(at: spawn.position, yaw: yaw, character, random: &random)
        case .larvalStalker:
            return LarvalStalker(
                at: point, yaw: yaw, player: CombatSpace.native(player.position), assets: assets.larvalStalker)
        case .stalker: return stalker(assets.stalker, spawn, at: point, yaw: yaw)
        // European discs have Mumblers in the place of all Grey Children.
        case .greyChild, .mumbler: return stalker(assets.mumbler(in: map), spawn, at: point, yaw: yaw)
        case .hangedScratcher:
            return ScratcherSpawn(step: spawn.start).map {
                var scratcher = HangedScratcher(
                    $0, at: point, yaw: yaw, difficulty: difficulty, assets: assets.scratcher, random: &random)
                scratcher.ceiling = Self.ceilings[map]
                return scratcher
            }
        case .creeper:
            var creeper = Creeper(
                at: point, yaw: yaw, difficulty: difficulty, assets: assets.creeper, step: spawn.start, random: &random)
            // Only the sewer's copy of the enemy sets the flag.
            creeper.isSilentOnRadio = map == MapName(5, 0)
            return creeper
        case .romper:
            return Romper(at: point, yaw: yaw, difficulty: difficulty, assets: assets.romper, random: &random)
        case .splitHead:
            var boss = SplitHead(
                at: point, yaw: yaw, player: CombatSpace.native(player.position), assets: assets.splitHead)
            boss.isWaiting = !hasMetSplitHead
            return boss
        case .puppetNurse: return puppet(assets.nurse, PuppetLook(step: spawn.start), spawn, at: point, yaw: yaw)
        case .puppetDoctor: return puppet(assets.doctor, PuppetLook(head: 0, palette: 0), spawn, at: point, yaw: yaw)
        case .bloodsucker:
            return Bloodsucker(
                spawn.start - Bloodsucker.steps.lowerBound, spawn: hasFedWorms ? .fed : .hungry, at: point, yaw: yaw,
                assets: assets.bloodsucker)
        }
    }

    private func groaner(
        at point: SIMD2<Float>, yaw: Int, _ character: Character, random: inout CombatRandom
    ) -> Groaner {
        // Every map with the enemy holds its own numbers for it.
        let species = character == .groaner ? GroanerMap.Species.groaner : .wormhead
        let usual: GroanerMap = species == .groaner ? .map2S02 : .map4S02
        let own = GroanerMap(rawValue: map.id).flatMap { $0.species == species ? $0 : nil } ?? usual
        return Groaner(
            point, yaw: yaw, collision: collision,
            stats: GroanerStats(
                random: &random, rules: CombatRules(difficulty: difficulty, laterTown: isLaterTown), map: own),
            spawn: .patrol,
            form: GroanerForm(assets, map: own))
    }

    private func stalker(_ kind: StalkerAssets, _ spawn: EnemySpawn, at point: SIMD3<Int>, yaw: Int) -> Stalker? {
        StalkerControl.Spawn(step: spawn.start).map {
            Stalker(at: point, yaw: yaw, spawn: $0, difficulty: difficulty, assets: kind)
        }
    }

    private func puppet(
        _ kind: PuppetAssets, _ look: PuppetLook, _ spawn: EnemySpawn, at point: SIMD3<Int>, yaw: Int
    ) -> Puppet? {
        PuppetControl.Spawn(step: spawn.start).map {
            Puppet(at: point, yaw: yaw, spawn: $0, look: look, difficulty: difficulty, assets: kind)
        }
    }
}
