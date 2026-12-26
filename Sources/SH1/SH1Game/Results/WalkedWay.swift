/// `walkDistance` and `runDistance`, in metres.
package struct WalkedWay: Codable, Equatable, Sendable {
    /// A thousand kilometres.
    private static let longest = 1_000_000.0

    private(set) var walked = 0.0, ran = 0.0

    init(walked: Double = 0, ran: Double = 0) {
        self.walked = walked
        self.ran = ran
    }

    /// Player_LowerBodyUpdate counts the way of a step by what the legs do. Everything but a walk is a run.
    mutating func add(_ metres: Double, as action: TownPlayer.Action) {
        switch action {
        case .idle, .turnLeft, .turnRight: break
        case .walk, .back, .stepLeft, .stepRight: walked += metres
        case .run, .runLeft, .runRight, .aboutFace, .wallStop: ran += metres
        }
    }

    mutating func add(_ other: Self) {
        walked = min(Self.longest, walked + other.walked)
        ran = min(Self.longest, ran + other.ran)
    }
}
