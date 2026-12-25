/// `field_E8_0`: where a bird goes when it fights nobody.
enum AirRole: Sendable, Equatable {
    /// Flies about freely.
    case roaming
    /// Stays around the place that its row in the map names, native Q12.
    case guarding(SIMD3<Int>)
    /// A larger bird that also stays around its place, and calls smaller ones to help.
    case leading(SIMD3<Int>)

    /// CHUNK_SIZE. A guard that is farther away from its post breaks off the fight, Q12.
    private static let leash = 40 * 4096

    var post: SIMD3<Int>? {
        switch self {
        case .roaming: nil
        case .guarding(let post), .leading(let post): post
        }
    }

    var isLeader: Bool {
        if case .leading = self { true } else { false }
    }

    /// sharedFunc_800DC67C. A leader follows Harry anywhere.
    func isTooFar(_ position: SIMD3<Int>) -> Bool {
        guard case .guarding(let post) = self else { return false }

        return AirField.length(position &- post) > Self.leash
    }
}
