/// The cursor of a scene in its track, in Q12 pictures.
struct SceneTimer: Sendable {
    /// Negative while no scene owns the camera.
    private(set) var time = 0

    static func pictures(_ count: Int) -> Int { count * 4096 }

    mutating func set(to picture: Int) { time = Self.pictures(picture) }

    /// Jumps to a picture unless the timer is past it.
    mutating func reach(_ picture: Int) { time = max(time, Self.pictures(picture)) }

    /// Goes on to a picture and stays there.
    ///
    /// - Parameter rate: Pictures a second.
    /// - Returns: Whether the timer has come to the picture.
    mutating func advance(raw: Int, rate: Int, to picture: Int) -> Bool {
        time = min(time + raw * rate, Self.pictures(picture))
        return time >= Self.pictures(picture)
    }

    mutating func stop() { time = -1 }

    /// `Event_CutsceneTimerAdvance`. A timer that has yet to reach the range only jumps to its start.
    ///
    /// - Parameters:
    ///   - rate: Pictures a second in Q12.
    ///   - clamps: Whether the timer stays on the last picture.
    /// - Returns: Whether it has passed the last picture.
    mutating func advance(raw: Int, rate: Int, over range: ClosedRange<Int>, clamps: Bool = true) -> Bool {
        let start = Self.pictures(range.lowerBound), end = Self.pictures(range.upperBound)
        guard time >= start else {
            time = start
            return false
        }

        time += raw * rate / 4096
        guard time > end else { return false }

        if clamps { time = end }
        return true
    }
}
