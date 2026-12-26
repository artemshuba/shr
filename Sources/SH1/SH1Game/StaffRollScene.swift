import SH1Assets

/// The names of the people who have made the game, over the song of an ending: GameState_Credits_Update.
package struct StaffRollScene: Sendable {
    /// What the world does for the scene.
    enum Effect: Equatable, Sendable {
        case stopMusic, stopSong
        /// The picture comes out of the color that hides it, or goes behind black.
        case reveal, cover
        case end
    }

    private enum Phase: Equatable {
        /// Nothing shows but the color of the end of the last scene.
        case waits(pictures: Int)
        case rolls, rests, leaves
        /// The picture stays black until the game is back.
        case closes(pictures: Int)
    }

    /// The size of the picture. Its origin is in the middle.
    package static let columns = 512, rows = 480

    /// Shares of the picture in a second. The way behind black has the usual speed.
    static let revealSpeed = 1.0
    /// Three pictures prepare the screen, and one second follows.
    private static let prelude = 53
    /// The names stay for three seconds at least, once the last one is there.
    private static let rest = 150
    /// The memory of the pictures is put back.
    private static let coda = 12
    /// Q12 seconds
    private static let second = 4096
    /// The first name starts at the lower edge, and a line leaves this far above the upper one.
    private static let lowerEdge = 240, pictureHeight = 504
    /// Two lines of the picture go by with every picture.
    private static let pace = 2
    /// Where the name of the studio stays.
    private static let studioRow = -24

    package let roll: StaffRoll
    /// Whether the scene before it has ended in white.
    package let isWhite: Bool
    /// Changes with every picture.
    package private(set) var clock: Int

    private let ending: StaffRoll.Ending
    private var phase = Phase.waits(pictures: Self.prelude)
    private var restLeft = Self.rest
    /// The part of a picture that the last ticks have left over, in units of ``second``.
    private var phaseOfPicture = 0

    /// The rows between two lines of names.
    private var lineHeight: Int { (ending.length * Self.pace - Self.pictureHeight) / roll.lines.count }
    /// `D_801E5E80`: lines for a row, in 65536ths.
    private var linesInRow: Int { 0x10000 / lineHeight }
    private var studioTop: Int {
        lineHeight * roll.lines.count + Self.rows - clock * Self.pace + Self.lowerEdge
    }
    /// Whether the name of the studio is in the middle.
    private var isOver: Bool { studioTop < Self.studioRow + 1 }

    package var showsNames: Bool {
        switch phase {
        case .rolls, .rests, .leaves: true
        case .waits, .closes: false
        }
    }

    init(_ roll: StaffRoll, ending: StaffRoll.Ending, isWhite: Bool) {
        self.roll = roll
        self.ending = ending
        self.isWhite = isWhite
        clock = ending.start
    }

    // MARK: - For the picture

    /// The lines of the picture by their numbers, and where they begin, from the middle down.
    package var lines: [(line: Int, top: Int)] {
        let way = clock * Self.pace
        let first = max(0, ((way - Self.pictureHeight) * linesInRow) >> 16)
        let last = min((way * linesInRow) >> 16, roll.lines.count - 1)
        guard first <= last else { return [] }

        return (first...last).map { ($0, $0 * lineHeight - way + Self.lowerEdge) }
    }
    /// The same for the name of the studio. Nil before it comes.
    package var studio: Int? {
        let top = studioTop
        return top < Self.lowerEdge ? max(top, Self.studioRow) : nil
    }

    // MARK: - Each tick

    /// - Parameter isPlaying: Whether the song is on.
    /// - Parameter isCovered: Whether the fade to black is over.
    /// - Parameter skips: Whether the player, who has seen this ending before, wants to go on.
    mutating func tick(raw: Int, isPlaying: Bool, isCovered: Bool, skips: Bool) -> [Effect] {
        var effects = [Effect]()
        if phase == .rolls && skips {
            clock = ending.length + (lineHeight * roll.lines.count + Self.rows) / 2
            effects.append(.stopSong)
        }

        phaseOfPicture += raw * StaffRoll.rate
        while phaseOfPicture >= Self.second {
            phaseOfPicture -= Self.second
            effects += advance(isPlaying: isPlaying && !skips, isCovered: isCovered)
        }
        return effects
    }

    private mutating func advance(isPlaying: Bool, isCovered: Bool) -> [Effect] {
        clock += 1
        switch phase {
        case .waits(let pictures):
            phase = pictures > 1 ? .waits(pictures: pictures - 1) : .rolls
            if pictures == Self.prelude { return [.stopMusic] }
            return pictures > 1 ? [] : [.reveal]
        case .rolls:
            guard isOver else { return [] }

            restLeft -= 1
            if !isPlaying { phase = .rests }
        case .rests:
            restLeft -= 1
            guard restLeft <= 0 else { return [] }

            phase = .leaves
            return [.cover]
        case .leaves:
            if isCovered { phase = .closes(pictures: Self.coda) }
        case .closes(let pictures):
            guard pictures > 1 else { return [.end] }

            phase = .closes(pictures: pictures - 1)
        }
        return []
    }
}
