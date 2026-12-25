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
