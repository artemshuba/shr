/// Walking and running speed from the stick, and the matching animation rate.
///
/// g_Player_MoveStickMag remembers the last tilt. It outlives the stick, for
/// example while Harry finishes a stride, until a digital direction clears it.
struct StickPace: Sendable {
    /// Q12 metres per second at the edge of the dead zone and at the rim.
    /// player_control.c 5011, 5425 and 5174. MAP0_S00 runs at the Normal zone speed.
    struct Range {
        static let walk = Range(slowest: 3072, fastest: 5734)
        static let back = Range(slowest: 3072, fastest: 4710)
        static let run = Range(slowest: 8192, fastest: 16384)
        /// Exploration keeps the Fast zone speed of 5 m/s everywhere.
        static let streetRun = Range(slowest: 8192, fastest: 5 * 4096)

        let slowest, fastest: Int
    }

    var stick = PlayerStick.neutral
    /// The tilt away from the center, 64...128, or zero for digital movement.
    private var magnitude = 0

    /// Reads the tilt along the direction of travel.
    mutating func latch(forward: Bool) {
        if let tilt = tilt(forward: forward) { magnitude = tilt }
    }

    /// The original clears the tilt after using it, so call this after ``speed(in:)``.
    mutating func unlatch(forward: Bool, pressed: Bool) {
        if pressed && tilt(forward: forward) == nil { magnitude = 0 }
    }

    /// func_80070B84.
    func speed(in range: Range) -> Int {
        guard magnitude != 0 else { return range.fastest }

        return range.slowest + (range.fastest - range.slowest) * excess(magnitude) / PlayerStick.deadZone
    }

    /// func_80070CF0. Only the keys with a foot down follow the stick.
    func runSpeed(in range: Range = .run, key: Int) -> Int {
        Self.isRunContact(key) ? speed(in: range) : range.fastest
    }

    /// Player_VariableAnimDurationGet, player_control.c 416–466, in Q12 keys per second.
    /// Returns nil where the clip keeps its digital rate.
    func keyRate(_ motion: PlayerLocomotion.Motion, key: Int) -> Int? {
        let live = tilt(forward: motion != .back)
        guard let tilt = live ?? (magnitude == 0 ? nil : magnitude) else { return nil }

        let excess = excess(tilt)
        switch motion {
        case .walk: return excess * 2662 / PlayerStick.deadZone * 16 + 12 * 4096
        case .run: return live != nil && !Self.isRunContact(key) ? 32 * 4096 : excess * 1024 + 16 * 4096
        case .back: return excess * 1638 / PlayerStick.deadZone * 4096 / 200 + 62_914
        default: return nil
        }
    }

    private static func isRunContact(_ key: Int) -> Bool {
        (30..<36).contains(key) || (40..<46).contains(key)
    }

    private func tilt(forward: Bool) -> Int? {
        let travel = forward ? -stick.y : stick.y
        return travel >= PlayerStick.deadZone ? travel : nil
    }

    private func excess(_ tilt: Int) -> Int { tilt - PlayerStick.deadZone }
}
