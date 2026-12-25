/// func_800E2950 of MAP6_S04: Cybil looks at the empty pistol and throws it away.
struct DisarmScene: Sendable {
    /// What the scene asks for on a tick.
    enum Effect: Equatable, Sendable {
        /// The picture cuts to Cybil, whose legs wait.
        case cuts
        case letsGo
        case leaves
    }

    private enum Phase { case beginning, waiting, throwing }

    /// Her legs wait for so long, in Q12 seconds.
    private static let pause = 4096

    private var phase = Phase.beginning
    private var time = 0

    /// - Parameter hasThrown: Whether the last key of the throw shows.
    mutating func tick(raw: Int, hasThrown: Bool) -> Effect? {
        let isFirst = phase == .beginning
        switch phase {
        case .beginning, .waiting:
            phase = .waiting
            time += raw
            guard time > Self.pause else { return isFirst ? .cuts : nil }

            phase = .throwing
            return .letsGo
        case .throwing: return hasThrown ? .leaves : nil
        }
    }
}
