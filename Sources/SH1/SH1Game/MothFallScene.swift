/// func_800D6800 of MAP4_S05: the Floatstinger falls out of the air, and the picture turns white.
///
/// Times are Q12 seconds.
struct MothFallScene: Sendable {
    /// What the scene asks for on a tick.
    enum Effect: Equatable, Sendable {
        /// The sound begins once more.
        case sounds
        /// The picture cuts to the moth.
        case cuts
        /// Harry and the moth keep their places.
        case places
        /// The moth lets go, and the picture begins to turn white.
        case falls
        case leaves
    }

    private enum Phase { case stopping, watching, falling, whitening }

    /// Harry gets this long to stand still.
    private static let stopTime = 4096
    private static let watchTime = 14336, fallTime = 8192
    /// How much of the picture turns white in a second.
    static let whiteSpeed = 0.2
    /// The sound swells so often, and each time takes a second and a half.
    private static let swells = 3, full = 4096

    private var phase = Phase.stopping
    private var time = 0
    private var soundTime = 0, soundCount = 0

    /// What the sound loses of its volume, 0 to 255.
    var attenuation: Int { -(level >> 4) & 0xff }
    private var level: Int { min(soundTime * 2 / 3, Self.full) }
    /// Whether the picture shows the moth.
    var isStaged: Bool { phase != .stopping }
    /// Whether the black bars go away.
    var isOpening: Bool { phase == .whitening }

    /// - Parameters:
    ///   - isStill: Whether Harry has stopped.
    ///   - isWhite: Whether nothing of the picture is left.
    mutating func tick(raw: Int, isStill: Bool, isWhite: Bool) -> [Effect] {
        var effects = advance(raw: raw, isStill: isStill, isWhite: isWhite)
        guard effects.last != .leaves else { return effects }

        if soundTime == 0 {
            effects.append(.sounds)
            soundCount += 1
        }
        soundTime += raw
        if level == Self.full && soundCount < Self.swells { soundTime = 0 }
        return effects
    }

    private mutating func advance(raw: Int, isStill: Bool, isWhite: Bool) -> [Effect] {
        time += raw
        switch phase {
        case .stopping:
            if isStill || time > Self.stopTime { enter(.watching) }
            return []
        case .watching:
            let isFirst = time == raw
            if isFirst {
                soundTime = 0
                soundCount = 0
            }
            if time > Self.watchTime { enter(.falling) }
            return isFirst ? [.cuts, .places] : [.places]
        case .falling:
            let isFirst = time == raw
            if time > Self.fallTime { enter(.whitening) }
            return isFirst ? [.falls] : []
        case .whitening:
            return isWhite ? [.leaves] : []
        }
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        time = 0
    }
}
