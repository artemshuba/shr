/// The functions of MAP4_S03 by which the Twinfeeler and the scenes around its fight raise dust and break the floor, by
/// their addresses on the European disc. SHR does not run them: the dust and the marks stay in one place through the
/// scenes and the fight, which is its own.
enum FloorWork: UInt32, CaseIterable {
    /// A puff of dust on the floor.
    case puff = 0x800d_3754  // func_800D19AC
    /// The larva begins a hole.
    case dig = 0x800d_51f4  // func_800D344C
    /// All of it goes.
    case clear = 0x800d_52f4  // func_800D354C
    /// One update, at the end of that of the larva.
    case stir = 0x800d_7b9c  // func_800D5DF4

    private typealias Character = ConsoleLayout.Character

    /// func_800D326C, which digs up out of the floor. The other script is func_800D3114, the way down.
    private static let risingScript: UInt32 = 0x800d_5014
    /// `TwinfeelerFlag_Underground`
    private static let undergroundFlag: UInt32 = 4

    /// What a call to it asks for.
    func request(_ call: MapCall, in memory: ConsoleMemory) -> ProgramRequest {
        let subject = call.arguments[0]
        switch self {
        case .puff: return .dust(at: memory.vector(at: subject) * [1, -1, -1])
        case .dig:
            return .dig(
                isUp: call.arguments[1] == Self.risingScript,
                at: memory.vector(at: subject &+ Character.x) * [1, -1, -1])
        case .clear: return .clearFloor
        case .stir:
            let flags = memory.word(subject &+ Character.feelerFlags)
            return .stirFloor(isUnderground: flags & Self.undergroundFlag != 0)
        }
    }
}
