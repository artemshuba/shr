/// Short HUD marks after a hit, counted in display frames of the original.
struct CombatMarkers: Sendable {
    private static let hitFrames = 22
    private static let hurtFrames = 30

    var showsHit: Bool { hit > 0 }
    var showsHurt: Bool { hurt > 0 }
    private var hit = 0
    private var hurt = 0
    private var time = 0.0

    mutating func markHit() {
        hit = Self.hitFrames
    }

    mutating func markHurt() {
        hurt = Self.hurtFrames
    }

    mutating func advance(frames: Double) {
        time += frames
        while time >= 1 {
            time -= 1
            hit = max(0, hit - 1)
            hurt = max(0, hurt - 1)
        }
    }
}
