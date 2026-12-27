/// The button of `controllerConfig.skip`. Gfx_MapMsg_Draw takes it for a new press in every picture while it is down.
struct SkipButton: Sendable {
    /// Pictures in a second.
    private static let frameRate = 25

    private(set) var isDown = false
    private var phase = 0

    mutating func set(down: Bool) {
        isDown = down
        phase = 0
    }

    /// Counts one simulation tick with a text.
    ///
    /// - Returns: Whether the original would draw a picture in it, with the button down.
    mutating func repeats() -> Bool {
        guard isDown else { return false }

        phase += Self.frameRate
        guard phase >= World.hz else { return false }

        phase -= World.hz
        return true
    }
}
