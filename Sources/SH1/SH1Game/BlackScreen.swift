/// `Screen_FadeStart`: the picture behind black or white, which it leaves or enters.
struct BlackScreen: Equatable, Sendable {
    enum Fade: Sendable { case reveals, covers }

    /// The value of a picture that shows nothing.
    private static let covered = 4095
    /// Shares of the picture in a second, for a fade that takes a third of one.
    static let usualSpeed = 3.0

    static let clear = BlackScreen(level: 0), black = BlackScreen(level: covered)

    private var level: Int
    private var fade: Fade?
    private var speed = usualSpeed
    /// The part of a level that the last steps have left over.
    private var rest = 0.0

    /// From 0 to 1.
    var opacity: Double { Double(level) / Double(Self.covered) }
    /// Screen_IsFadeNone.
    var isClear: Bool { level == 0 && fade == nil }
    /// Screen_IsFadeFinished.
    var isBlack: Bool { level == Self.covered && fade == nil }

    private init(level: Int) { self.level = level }

    mutating func start(_ next: Fade, speed: Double = usualSpeed) {
        fade = next
        self.speed = speed
        rest = 0
    }

    mutating func advance(raw: Int) {
        let exact = speed * Double(raw) + rest, step = Int(exact)
        rest = exact - Double(step)
        switch fade {
        case .reveals:
            level = max(0, level - step)
            if level == 0 { fade = nil }
        case .covers:
            level = min(Self.covered, level + step)
            if level == Self.covered { fade = nil }
        case nil: break
        }
    }
}
