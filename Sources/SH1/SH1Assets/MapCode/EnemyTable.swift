/// The enemies of a map once Harry comes into one of its rooms.
package struct EnemyTable: Sendable, Equatable {
    package let rows: [EnemySpawn]
    /// `g_SysWork.npcFlagId`: how many of them can be there at a time.
    package let slots: Int

    package init(rows: [EnemySpawn], slots: Int) {
        self.rows = rows
        self.slots = slots
    }
}

extension EnemyTable {
    private typealias Header = ConsoleLayout.Header
    private typealias Row = ConsoleLayout.EnemyRow

    /// The table of the map that is loaded. A row without a character of its own has that of its half.
    init(in memory: ConsoleMemory) {
        let table = Header.address(Header.enemies), groups = Header.address(Header.enemyGroups)
        rows = (0..<Row.count).compactMap { index in
            let row = table &+ UInt32(index * Row.size)
            let start = Int(Int8(bitPattern: memory.byte(row &+ Row.start)))
            let ownCharacter = Int(Int8(bitPattern: memory.byte(row &+ Row.character)))
            let group = Int(memory.byte(groups &+ (index < Row.group ? 0 : 1)))
            let character = ownCharacter > 0 ? ownCharacter : group
            guard start != 0, character > 0 else { return nil }

            return EnemySpawn(
                row: index, character: character,
                position: SIMD2(Float(memory.signedWord(row)), -Float(memory.signedWord(row &+ Row.z))) / 4096,
                yaw: Float(memory.byte(row &+ Row.yaw)) * .pi / 128, start: start,
                // Four signed bits.
                difficulty: Int(Int8(bitPattern: memory.byte(row &+ Row.difficulty) << 4) >> 4))
        }
        slots = Int(memory.byte(ConsoleLayout.Address.work &+ ConsoleLayout.Work.enemySlots))
    }
}
