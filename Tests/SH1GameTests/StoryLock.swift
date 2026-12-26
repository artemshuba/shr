import SHCore
@testable import SH1Assets
@testable import SH1Game

/// The lock of MAP5_S01 as its picture shows it: four discs between the parts of the frame, and two arrows.
struct StoryLock {
    /// The objects of the model that are discs, and the direction in which one shows a zero.
    private static let parts = 1...4, zero = 2816
    /// Units of a turn from one number to the next.
    private static let step = 512, turn = 4096
    /// The upper corner of the arrows beside the lowest disc, and how far the next one is.
    private static let lowestArrow = 29, arrowStep = 20

    /// What the discs show, from the lowest one. Nil for one that turns.
    let discs: [Int?]
    /// The disc that the arrows show.
    let selection: Int

    /// Nil for a picture of something else.
    init?(_ picture: StoryPicture?) {
        guard case .things(let things)? = picture?.subject, let arrow = things.shapes.first?.corners.first else {
            return nil
        }

        discs = things.things.filter { Self.parts.contains($0.part) }.map { disc in
            let way = (disc.turn.y - Self.zero + Self.turn) % Self.turn
            return way.isMultiple(of: Self.step) ? way / Self.step : nil
        }
        selection = (Self.lowestArrow - arrow.point.y) / Self.arrowStep
    }

    /// - Returns: The buttons for the next picture.
    func turn(to wanted: [Int]) -> Set<Control> {
        guard let wrong = zip(discs, wanted).enumerated().first(where: { $0.element.0 != $0.element.1 }) else {
            return []
        }
        guard wrong.offset == selection else { return [.forward] }

        return discs[selection] == nil ? [] : [.left]
    }
}
