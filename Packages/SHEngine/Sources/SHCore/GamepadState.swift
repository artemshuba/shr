import simd

/// One snapshot of a controller. Stick axes run -1...1 with +X right and +Y up.
public struct GamepadState: Equatable, Sendable {
    /// A trigger resting near a single threshold would press and release repeatedly.
    private static let triggerPress: Float = 0.5
    private static let triggerRelease: Float = 0.3

    public var buttons: Set<GamepadButton>
    public var leftStick, rightStick: SIMD2<Float>

    public init(buttons: Set<GamepadButton> = [], leftStick: SIMD2<Float> = .zero, rightStick: SIMD2<Float> = .zero) {
        self.buttons = buttons
        self.leftStick = leftStick
        self.rightStick = rightStick
    }

    /// Buttons that went down since `previous`, in declaration order.
    public func pressed(since previous: Self) -> [GamepadButton] {
        GamepadButton.allCases.filter { buttons.contains($0) && !previous.buttons.contains($0) }
    }

    /// Buttons that went up since `previous`, in declaration order.
    public func released(since previous: Self) -> [GamepadButton] {
        previous.pressed(since: self)
    }

    public mutating func set(_ button: GamepadButton, down: Bool) {
        if down { buttons.insert(button) } else { buttons.remove(button) }
    }

    /// Turns the travel of an analog trigger, 0...1, into a button.
    public mutating func setTrigger(_ button: GamepadButton, travel: Float) {
        set(button, down: travel >= (buttons.contains(button) ? Self.triggerRelease : Self.triggerPress))
    }
}

extension SIMD2<Float> {
    /// Removes a round dead zone from a stick and rescales the rest to start at zero.
    public func pastDeadZone(_ radius: Float) -> Self {
        let tilt = simd_length(self)
        guard tilt > radius else { return .zero }

        return self / tilt * (Swift.min(1, tilt) - radius) / (1 - radius)
    }
}
