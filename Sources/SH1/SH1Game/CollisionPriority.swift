/// CharaCollisionState of a body that others can touch. States 0 and 1 never reach a query.
enum CollisionPriority: Int, Comparable, Sendable {
    /// State 2, a Creeper or a Hanged Scratcher. Bodies of ``normal`` priority press into it and slow down.
    case low = 2
    /// State 3, Harry and every other enemy.
    case normal
    /// State 4, a Hanged Scratcher in its drop. It ignores all lower bodies.
    case high

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}
