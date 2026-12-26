/// `s_CollisionSurface`: what a function of a map hears about the floor at a place.
package struct ProgramFloor: Equatable, Sendable {
    /// `e_FloorType` takes the lowest bits of ``answer``.
    private static let kindBits = 8

    /// Q12, with Y down.
    package let height: Int
    /// A value of `e_FloorType`.
    package let kind: Int

    /// Both in the one number that answers a request.
    package var answer: Int { height << Self.kindBits | kind }

    package init(height: Int, kind: Int) {
        self.height = height
        self.kind = kind
    }

    package init(answer: Int) {
        self.init(height: answer >> Self.kindBits, kind: answer & (1 << Self.kindBits - 1))
    }
}
