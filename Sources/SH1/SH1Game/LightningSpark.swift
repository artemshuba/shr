import SH1Assets

/// A spark or a flash of the lightning, func_800DA884 with func_800D88E8 and func_800D9114.
struct LightningSpark: Sendable {
    /// What there is to see of it on one frame.
    struct Picture: Equatable, Sendable {
        /// Native Q12
        let position: SIMD3<Int>
        let frame: LightningSprite.Frame
        /// Q12
        let size: Int
        /// 8 bits
        let light: Int
    }

    /// The brightness of a spark and of a flash, 8 bits.
    static let sparkLight = 128, flashLight = 30
    /// 2.5 in Q12
    static let flashSize = 10240
    /// After so many frames it fades by so much in each.
    private static let bright = 8, fade = 10

    /// Native Q12
    let position: SIMD3<Int>
    /// Which of ``MonsterIncubatorAssets/sprites`` it plays.
    let sprite: Int
    /// Q12
    let size: Int
    /// The wait before it starts in Q12 seconds, then the frames until it fades.
    private(set) var wait: Int
    private(set) var isStarted = false
    private(set) var frame = 0
    /// How many frames of the original the picture stays.
    private(set) var rest = 0
    private(set) var light: Int
    private(set) var fading = 0
    private(set) var isAlive = true

    init(_ sprite: Int, at position: SIMD3<Int>, size: Int, light: Int, delay: Int) {
        self.sprite = sprite
        self.position = position
        self.size = size
        self.light = light
        wait = delay
    }

    /// One frame of the original. Nil while there is nothing to see.
    mutating func advance(_ delta: Int, frames: [LightningSprite.Frame]) -> Picture? {
        guard isStarted else {
            if wait <= 0 {
                wait = Self.bright
                isStarted = true
            } else {
                wait -= delta
            }
            return nil
        }

        if wait < 0 { fading = Self.fade }
        wait -= 1
        let picture = Picture(position: position, frame: frames[frame], size: size, light: light)
        if rest > 0 {
            rest -= 1
        } else {
            frame += 1
            isAlive = frame < frames.count
            rest = isAlive ? frames[frame].rest : 0
        }
        return picture
    }

    /// Not on the frame that it appears on.
    mutating func dim() { light = max(0, light - fading) }
}
