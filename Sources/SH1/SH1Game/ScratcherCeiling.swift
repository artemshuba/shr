/// Where a Hanged Scratcher drops from the ceiling because there is none any more: sharedFunc_800D3214_5_s00. Each map
/// with the enemy has its own places.
enum ScratcherCeiling: Sendable {
    /// MAP5_S00
    case sewer
    /// MAP6_S03
    case lowerSewer

    /// `FloorType_7`, over which it never drops.
    private static let gap = 7

    /// - Parameter place: Native Q12 position.
    func ends(at place: SIMD3<Int>, material: Int) -> Bool {
        guard material != Self.gap else { return false }

        return switch self {
        case .sewer: Self.sewerEnds(x: place.x, z: place.z)
        case .lowerSewer: Self.lowerSewerEnds(x: place.x, z: place.z)
        }
    }

    private static func sewerEnds(x: Int, z: Int) -> Bool {
        if x > metres(-40) { return z > metres(-9) }
        if x > metres(-80) {
            return (metres(-62)...metres(-57)).contains(x) && (z > metres(-10) || z < metres(-14))
        }
        return z <= metres(-89) && x >= metres(-89)
    }

    private static func lowerSewerEnds(x: Int, z: Int) -> Bool {
        let farTunnel = metres(57)...metres(63), nearTunnel = metres(17)...metres(23)
        if x < 0 {
            if z < metres(38) { return true }
            return farTunnel.contains(z) && (x < metres(-22) || x > metres(-18))
        }

        let tunnel = z > metres(40) ? farTunnel : nearTunnel
        return tunnel.contains(z) && (x < metres(18) || x > metres(22))
    }

    private static func metres(_ value: Int) -> Int { value * 4096 }
}
