import SH1Assets

/// `Screen_FadeStart`: the picture behind black or white, which it leaves or enters.
struct BlackScreen: Equatable, Sendable {
    enum Fade: Sendable { case reveals, covers }

    /// The value of a picture that shows nothing.
    private static let covered = 4095
    /// Shares of the picture in a second, for a fade that takes a third of one.
    static let usualSpeed = 3.0

    static let clear = BlackScreen(level: 0), black = BlackScreen(level: covered)

    /// Whether it is white. That adds to the picture.
    private(set) var isWhite = false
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

    /// Whether the picture goes black, or already is.
    var isCovering: Bool { fade == .covers || isBlack }

    /// g_Screen_FadeStatus, for the functions of a map.
    var programFade: ProgramState.Fade {
        switch fade {
        case .reveals: .reveals
        case .covers: .covers
        case nil: level == 0 ? .clear : .black
        }
    }
    /// The same screen once its fade is over.
    var finished: Self {
        switch fade {
        case .reveals: .clear
        case .covers: .black
        case nil: self
        }
    }

    private init(level: Int) { self.level = level }

    /// g_ScreenFadeTimestep, where zero stands for the usual speed.
    private static func speed(_ step: Int) -> Double {
        step == 0 ? usualSpeed : Double(step) / 4096
    }

    mutating func start(_ next: Fade, speed: Double = usualSpeed, isWhite: Bool = false) {
        fade = next
        self.isWhite = isWhite
        self.speed = speed
        rest = 0
    }

    /// Goes on from what a function of a map has made of g_Screen_FadeStatus.
    mutating func follow(_ state: ProgramState) {
        let speed = Self.speed(state.fadeSpeed)
        switch state.fade {
        case .clear: self = .clear
        case .black:
            self = .black
            isWhite = state.isFadeWhite
        case .covers:
            if state.restartsFade { level = 0 }
            start(.covers, speed: speed, isWhite: state.isFadeWhite)
        case .reveals:
            if state.restartsFade { level = Self.covered }
            start(.reveals, speed: speed, isWhite: state.isFadeWhite)
        }
    }

    /// Map_WorldObjectsUpdate changes g_ScreenFadeTimestep while a fade goes on.
    ///
    /// - Parameter next: Q12 shares of the picture in a second.
    mutating func changeSpeed(to next: Int) {
        guard fade != nil else { return }

        speed = Self.speed(next)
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
