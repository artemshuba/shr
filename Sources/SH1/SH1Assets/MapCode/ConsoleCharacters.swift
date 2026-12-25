/// The characters of the world in the memory of the console. Those that SHR runs itself are only there for the
/// functions that look for them.
extension ConsoleMemory {
    private typealias Work = ConsoleLayout.Work
    private typealias Character = ConsoleLayout.Character

    /// `AnimFlag_Visible`
    private static let visible: UInt16 = 2

    /// The places of those whom the functions of a map have brought.
    var actorSlots: [Int] {
        (0..<Work.enemyCount).filter { Self.isActor(byte(Self.character(in: $0) &+ Character.kind)) }
    }

    /// The first place without somebody whom the functions move. The enemies of SHR make room.
    var freeSlot: Int? {
        let taken = Set(actorSlots)
        return (0..<Work.enemyCount).first { !taken.contains($0) }
    }

    /// Whether the functions of a map move somebody, by the `e_CharaId`. The enemies that SHR moves are only there as
    /// `Character.anyEnemy`.
    static func isActor(_ kind: UInt8) -> Bool {
        kind > Character.lastEnemy || StagedEnemy(rawValue: Int(kind)) != nil
    }

    /// `materialBlendMode` of CHARA_FILE_INFOS.
    ///
    /// - Parameter character: `e_CharaId`
    func blendMode(of character: Int) -> BlendMode {
        let row = UInt32(CharacterFiles.table + character * CharacterFiles.rowSize)
        let mode = Int(half(row &+ UInt32(CharacterFiles.blendMode))) >> CharacterFiles.blendModeShift
        return BlendMode(rawValue: mode) ?? .average
    }

    static func character(in slot: Int) -> UInt32 {
        ConsoleLayout.Address.work &+ Work.enemies &+ UInt32(slot) * Character.size
    }

    /// Chara_Spawn
    ///
    /// - Parameter place: East and north, in the units of the original.
    mutating func bring(
        _ kind: UInt8, to slot: Int, at place: SIMD2<UInt32>, floor: UInt32, yaw: UInt16, start: UInt8, row: Int = 0
    ) {
        let character = Self.character(in: slot)
        for offset in stride(from: 0, to: Character.size, by: 4) { write(UInt32(0), at: character &+ offset) }
        write(kind, at: character &+ Character.kind)
        write(start, at: character &+ Character.start)
        write(UInt8(truncatingIfNeeded: row), at: character &+ Character.row)
        write(place.x, at: character &+ Character.x)
        write(floor, at: character &+ Character.y)
        write(place.y, at: character &+ Character.z)
        write(yaw, at: character &+ Character.yaw)
        write(Self.visible, at: character &+ Character.clipFlags)
    }

    /// The enemies around Harry. Any kind of them counts for the functions that look here.
    mutating func write(healthAround: [Int]) {
        let taken = Set(actorSlots)
        var health = healthAround[...]
        for slot in 0..<Work.enemyCount where !taken.contains(slot) {
            let enemy = Self.character(in: slot), next = health.popFirst()
            write(UInt8(next == nil ? 0 : Character.anyEnemy), at: enemy &+ Character.kind)
            write(UInt32(bitPattern: Int32(next ?? 0)), at: enemy &+ Character.health)
        }
    }

    /// The merry-go-round looks at the first character.
    mutating func write(_ rider: CarouselRider) {
        let cybil = Self.character(in: 0)
        write(UInt32(rider.isRacing ? 1 : 0), at: cybil &+ Character.cybilState)
        write(rider.rides ? Character.rideClip : 0, at: cybil &+ Character.cybilClip)
        write(UInt16(truncatingIfNeeded: rider.horse), at: cybil &+ Character.cybilHorse)
    }

    func isVisible(_ slot: Int) -> Bool {
        half(Self.character(in: slot) &+ Character.clipFlags) & Self.visible != 0
    }
}
