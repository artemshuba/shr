import SH1Assets

/// Vibration_GasWeaponEngineUpdate: how hard the running motor of the saw or the drill shakes.
struct EngineShake: Sendable {
    private static let rate = 50
    /// How much the strength grows, and at random on top. It starts over at ``limit``.
    private static let sawStep = (least: 20, more: 16), drillStep = (least: 60, more: 20)
    private static let limit = 128, idle = 32

    /// The pictures since the game began. The original never sets this byte back, so once it has come to the interval
    /// the strength changes on every update until the byte runs over.
    private var timer: UInt8 = 0
    private var strength = 0

    var request: Vibration.Request { Vibration.Request(script: .engine, strength: strength + Self.idle) }

    /// - Parameter elapsed: Q12 time of one frame of the original.
    mutating func advance(_ elapsed: Int, weapon: Weapon, random: inout CombatRandom) {
        timer &+= UInt8(clamping: (elapsed * Self.rate + 2048) / 4096)
        let isSaw = weapon == .chainsaw
        guard timer >= (isSaw ? 5 : 20) else { return }

        let step = isSaw ? Self.sawStep : Self.drillStep
        strength = (strength + (random.randomQ12(.vibration) * step.more) >> 12 + step.least) % Self.limit
    }
}
