import SHCore

/// The buttons of the menus between two display updates.
struct MenuInput: Sendable {
    private static let ways: Set<MenuButton> = [.up, .down, .left, .right]

    /// What is down, whether a menu is open or not.
    private var held = Set<MenuButton>()
    private var directions = Set<MenuButton>()
    /// What has gone down since the last picture. A short press is over before the next one.
    private var pressed = Set<MenuButton>()
    /// The buttons of the pad that have gone down since the last picture.
    private(set) var pressedPad = Set<PadButton>()
    /// From -64 to 64 with Y down.
    private(set) var stick = SIMD2<Int>.zero

    /// Everything that counts for the next picture.
    var buttons: Set<MenuButton> { held.union(directions).union(pressed) }

    mutating func set(_ button: MenuButton, down: Bool) {
        if down {
            if held.insert(button).inserted { pressed.insert(button) }
        } else {
            held.remove(button)
        }
    }

    mutating func press(_ button: PadButton) { pressedPad.insert(button) }

    /// The directions are those that Harry walks with. Two opposite ones cancel each other.
    mutating func point(_ controls: Set<Control>, stick: PlayerStick) {
        let controls = stick.steer(controls)
        let ways: [(Control, Control, MenuButton)] = [
            (.forward, .backward, .up), (.backward, .forward, .down), (.left, .right, .left), (.right, .left, .right),
        ]
        directions = Set(ways.filter { controls.contains($0.0) && !controls.contains($0.1) }.map(\.2))
        self.stick = stick.travel
    }

    /// The directions that are down.
    var ways: Set<MenuButton> { held.union(directions).intersection(Self.ways) }

    /// The way of the stick for the functions of a map. The four directions tilt it by 45: Joy_Update.
    var programStick: SIMD2<Int> {
        guard stick == .zero else { return stick }

        let tilt = 45, buttons = buttons
        func way(_ plus: MenuButton, _ minus: MenuButton) -> Int {
            (buttons.contains(plus) ? tilt : 0) - (buttons.contains(minus) ? tilt : 0)
        }
        return [way(.right, .left), way(.down, .up)]
    }

    mutating func clearPresses() {
        pressed = []
        pressedPad = []
    }

    /// Takes the presses since the last call.
    mutating func takePresses() -> Set<MenuButton> {
        defer { clearPresses() }
        return pressed
    }
}
