import SH1Assets
import simd

/// Which enemies of a map are there: Game_NpcRoomInitSpawn, and the part of Game_NpcUpdate that takes distant ones away.
struct StorySpawner: Sendable {
    /// An enemy that comes into a slot.
    struct Arrival: Sendable {
        let slot: Int
        let spawn: EnemySpawn
    }

    /// Enemies appear this close to Harry, in metres. While he walks they never appear closer than ``nearest``.
    private static let farthest: Float = 22, nearest: Float = 20
    /// They leave their slots at this distance, and dead ones earlier in the streets.
    private static let leavingDistance: Float = 40, deadLeavingDistance: Float = 24
    /// Where a helper begins, in metres east of Harry, and its first step.
    private static let helperDistance: Float = 20, helperStart = 10

    private(set) var table: EnemyTable
    /// The row of the enemy in each slot. Nil for a free one.
    private(set) var rows: [Int?]
    /// `field_228C`: the rows that are there. A helper of the birds shares one with another enemy, and the first of
    /// them to leave gives it back.
    private var present = Set<Int>()

    /// Starts over with the enemies of a room. All slots are free.
    init(_ table: EnemyTable = EnemyTable(rows: [], slots: 0)) {
        self.table = table
        rows = [Int?](repeating: nil, count: table.slots)
    }

    /// The map has changed its enemies while Harry is there. Those in the slots stay.
    mutating func change(to table: EnemyTable) {
        self.table = table
        rows += [Int?](repeating: nil, count: max(0, table.slots - rows.count))
    }

    /// Whether an enemy is too far from Harry to stay.
    static func leaves(_ enemy: any CombatEnemy, harry: SIMD2<Float>, isInterior: Bool) -> Bool {
        leaves(enemy.point, isDead: enemy.healthQ12 < 0, harry: harry, isInterior: isInterior)
    }

    static func leaves(_ point: SIMD2<Float>, isDead: Bool, harry: SIMD2<Float>, isInterior: Bool) -> Bool {
        let limit = !isInterior && isDead ? deadLeavingDistance : leavingDistance
        return simd_distance(point, harry) > limit
    }

    /// - Parameters:
    ///   - living: One bit for each row that has not died for good.
    ///   - difficulty: See ``MapSituation/difficulty``.
    ///   - isArriving: Whether Harry has just come into the room, so that enemies can also be close to him.
    ///   - canBePlaced: Whether SHR has the enemy of a row.
    mutating func fill(
        around harry: SIMD2<Float>, living: UInt32, difficulty: Int, isArriving: Bool,
        canBePlaced: (EnemySpawn) -> Bool
    ) -> [Arrival] {
        var arrivals = [Arrival]()
        for spawn in table.rows {
            guard let slot = rows.prefix(table.slots).firstIndex(of: nil) else { break }
            guard living >> UInt32(spawn.row) & 1 != 0, !present.contains(spawn.row), spawn.difficulty <= difficulty
            else { continue }

            let distance = simd_distance(spawn.position, harry)
            guard distance <= Self.farthest, isArriving || distance > Self.nearest, canBePlaced(spawn) else { continue }

            rows[slot] = spawn.row
            present.insert(spawn.row)
            arrivals.append(Arrival(slot: slot, spawn: spawn))
        }
        return arrivals
    }

    /// A leader of the birds has called a smaller one, which gets the next row's number: sharedFunc_800DD13C.
    ///
    /// - Returns: Nil if no slot is free.
    mutating func call(to leader: Int, harry: SIMD2<Float>, character: Int) -> Arrival? {
        guard let row = rows[leader].map({ $0 + 1 }), let slot = rows.prefix(table.slots).firstIndex(of: nil)
        else { return nil }

        rows[slot] = row
        present.insert(row)
        let spawn = EnemySpawn(
            row: row, character: character, position: harry + [Self.helperDistance, 0], yaw: 0,
            start: Self.helperStart, difficulty: 0)
        return Arrival(slot: slot, spawn: spawn)
    }

    /// A scene has brought an enemy.
    ///
    /// - Returns: Nil if no slot is free.
    mutating func occupy(row: Int) -> Int? {
        guard let slot = rows.prefix(table.slots).firstIndex(of: nil) else { return nil }

        rows[slot] = row
        present.insert(row)
        return slot
    }

    func slot(of row: Int) -> Int? { rows.firstIndex(of: row) }

    func row(in slot: Int) -> Int? { rows.indices.contains(slot) ? rows[slot] : nil }

    /// Frees a slot. Its enemy can come back.
    mutating func leave(_ slot: Int) {
        rows[slot].map { _ = present.remove($0) }
        rows[slot] = nil
    }
}
