import SH1Assets

/// One flame of the fire that falls around Harry, or something that comes off it, `s_800F3D48` in the decompilation.
struct FallingFire: Sendable {
    typealias Vector = SIMD3<Int>

    /// What moves it.
    enum Kind: Sendable {
        /// Falls and rolls towards its way, func_800D9DF8.
        case streak
        /// Has come to the ground, but does not burn there yet.
        case landed
        /// Burns on the ground, func_800D9C20.
        case flame
        /// Flies apart and slows down, func_800D95D4.
        case spark
        /// Moves evenly, func_800D9740.
        case shred, wisp, drip
    }

    /// How far a flame on the ground has got.
    enum Phase: Sendable { case kindles, burns, dies }

    var kind: Kind
    var phase = Phase.kindles
    /// Native Q12
    var position: Vector
    /// Q12 metres a second.
    var velocity = Vector.zero
    /// Q12
    var size: Int
    /// 8 bits
    var light: Int
    /// How long a flame goes on burning or dying, Q12 seconds.
    var timer = 0
    /// How fast it moves along the Z axis on top of its own way, native Q12 metres a second.
    var drift = 0
    /// Whether it is new in this frame. It moves on after all the others.
    var isNew = true
    private var frame: Int
    /// How many frames of the original the picture stays.
    private var rest = 0

    init(_ kind: Kind, at position: Vector, velocity: Vector = .zero, size: Int, light: Int, frame: Int = 0) {
        self.kind = kind
        self.position = position
        self.velocity = velocity
        self.size = size
        self.light = light
        self.frame = frame
    }

    /// Goes on from another picture.
    mutating func show(_ frame: Int) { self.frame = frame }

    mutating func move(_ delta: Int) { position &+= (velocity &* delta) &>> 12 }

    mutating func burn(_ delta: Int) { timer -= delta }

    /// func_800D88E8
    ///
    /// - Returns: The number of the picture on this frame, and whether it was the last one.
    mutating func turn(_ sprite: LightningSprite) -> (picture: Int, isOver: Bool) {
        // The last record of a loop shows the first picture itself.
        if sprite.loops, frame == sprite.frames.count { frame = 0 }
        let picture = frame
        if rest > 0 {
            rest -= 1
        } else {
            frame += 1
            rest = frame < sprite.frames.count ? sprite.frames[frame].rest : 0
        }
        return (picture, !sprite.loops && frame == sprite.frames.count)
    }
}
