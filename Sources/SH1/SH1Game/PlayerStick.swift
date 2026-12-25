import SHCore

/// The left stick as Player_Controller reads it, player_control.c 8574–8600.
/// Raw axes run -128...127 with +Y toward the player. The zone is lopsided:
/// -65 engages on the negative side and 64 on the positive side.
package struct PlayerStick: Equatable, Sendable {
    /// STICK_DEADZONE. It is also the travel left between the zone and the rim.
    static let deadZone = 64
    package static let neutral = PlayerStick(x: 0, y: 0)

    let x, y: Int

    private var directions: Set<Control> {
        var result: Set<Control> = []
        if y < -Self.deadZone { result.insert(.forward) }
        if y >= Self.deadZone { result.insert(.backward) }
        if x < -Self.deadZone { result.insert(.left) }
        if x >= Self.deadZone { result.insert(.right) }
        return result
    }

    package var isEngaged: Bool { !directions.isEmpty }

    /// Whether a run started with ``PlayerAction/toggleRun`` goes on. Running backward
    /// in the original style is a jump, which takes a deliberate press.
    package func sustainsRun(_ movement: MovementStyle) -> Bool {
        switch movement {
        case .original: isEngaged && !directions.contains(.backward)
        case .cameraRelative: MoveIntent([], stick: self) != nil
        }
    }

    /// Steering strength, 1...64. A digital direction always steers at 64.
    var turnStrength: Int {
        if x < -Self.deadZone { return -x - Self.deadZone }
        if x >= Self.deadZone { return x - (Self.deadZone - 1) }
        return Self.deadZone
    }

    /// How far each axis is past the zone, from -64 to 64 with Y toward the player: `normalizedSticks`.
    var travel: SIMD2<Int> { [Self.travel(x), Self.travel(y)] }

    private static func travel(_ value: Int) -> Int {
        value < -deadZone ? value + deadZone : value >= deadZone ? value - (deadZone - 1) : 0
    }

    /// Axes of -1...1 with +Y away from the player.
    var tilt: SIMD2<Float> { SIMD2(Float(x), -Float(y)) / 127 }

    /// How far each axis is past the zone, 0...1. A digital direction counts as one.
    var strength: SIMD2<Float> {
        let vertical = max(-y, y) >= Self.deadZone ? max(-y, y) - Self.deadZone : Self.deadZone
        return SIMD2(Float(turnStrength), Float(vertical)) / Float(Self.deadZone)
    }

    /// The same tilt toward the player. The positive side ends one short of the negative one.
    var reversed: PlayerStick { PlayerStick(x: x, y: min(127, -y)) }

    init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    /// Straight ahead, from the edge of the zone at zero to the rim at one.
    static func forward(strength: Float) -> Self {
        PlayerStick(x: 0, y: -(deadZone + 1) - Int(strength.clamped(0...1) * Float(deadZone - 1)))
    }

    /// Converts axes of -1...1 with +Y away from the player.
    package init(tilt: SIMD2<Float>) {
        func raw(_ value: Float) -> Int { Int((value.clamped(-1...1) * (value < 0 ? 128 : 127)).rounded()) }
        self.init(x: raw(tilt.x), y: raw(-tilt.y))
    }

    /// An engaged stick replaces all four digital directions, as in the original.
    func steer(_ controls: Set<Control>) -> Set<Control> {
        guard isEngaged else { return controls }

        return controls.subtracting([.forward, .backward, .left, .right]).union(directions)
    }
}
