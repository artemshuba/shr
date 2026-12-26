/// The buttons of one picture of a menu: Joy_ControllerDataUpdate.
struct MenuPad: Sendable {
    /// Pictures that a button is held before it repeats, and between two repeats: half a second of an NTSC console.
    private static let firstRepeat = 30, nextRepeat = 3

    private(set) var held = Set<MenuButton>()
    /// What went down with this picture.
    private(set) var clicked = Set<MenuButton>()
    /// The same, and again and again while nothing else changes.
    private(set) var pulsed = Set<MenuButton>()
    /// The same for the buttons of the pad itself, whatever they do.
    private(set) var clickedPad = Set<PadButton>()
    /// The left stick or the directions, from -64 to 64 with Y down: `normalizedSticks`.
    private(set) var stick = SIMD2<Int>.zero
    private var ticks = 0

    /// `pulsedGui`: a direction, of which up and down come first and opposite ones cancel each other.
    var pulsedWay: MenuButton? {
        for (first, second) in [(.up, .down), (.left, .right)] as [(MenuButton, MenuButton)]
        where pulsed.contains(first) != pulsed.contains(second) {
            return pulsed.contains(first) ? first : second
        }
        return nil
    }
    /// Whether one of the four buttons on the upper side of the pad has gone down.
    var hasClickedShoulder: Bool {
        !clicked.isDisjoint(with: [.leftShoulder, .rightShoulder, .leftTrigger, .rightTrigger])
    }

    /// - Parameters:
    ///   - held: What is down now, or was at any time since the last picture.
    ///   - pressed: The buttons of the pad that have gone down since the last picture.
    ///   - stick: How far the stick is out of its middle.
    mutating func update(_ held: Set<MenuButton>, pressed: Set<PadButton> = [], stick: SIMD2<Int> = .zero) {
        clickedPad = pressed
        let way = SIMD2(
            Self.axis(held.contains(.left), held.contains(.right)),
            Self.axis(held.contains(.up), held.contains(.down)))
        self.stick = [stick.x == 0 ? way.x : stick.x, stick.y == 0 ? way.y : stick.y]
        clicked = held.subtracting(self.held)
        ticks = held == self.held ? ticks + 1 : 0
        self.held = held
        guard ticks >= Self.firstRepeat else {
            pulsed = clicked
            return
        }

        pulsed = held
        ticks = Self.firstRepeat - Self.nextRepeat
    }

    /// What a direction of the pad counts for as a stick.
    private static func axis(_ low: Bool, _ high: Bool) -> Int { low == high ? 0 : low ? -45 : 45 }

    func hasClicked(_ button: MenuButton) -> Bool { clicked.contains(button) }
}
