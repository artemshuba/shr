/// How the last picture shines through the next one in a scene, such as the one in which Dahlia throws Cybil back,
/// func_800E3F30 (PAL 0x800e5b48).
///
/// Every function that does so draws the picture on the screen over half of the new one. A pixel of it lets the new one
/// through only once SetDrawStp has marked it, so the first time covers everything.
package enum Afterimage: Sendable {
    /// Nothing shows yet, but this picture may be the last one before the function begins.
    case records
    /// The last picture stands still.
    case holds
    case blends

    /// - Parameters:
    ///   - last: The one of the picture before.
    ///   - isLeft: Whether the function has drawn the last picture.
    ///   - isNear: Whether a function is at work that can draw it.
    init?(after last: Self?, isLeft: Bool, isNear: Bool) {
        switch (last, isLeft) {
        case (.holds?, true), (.blends?, true): self = .blends
        case (_, true): self = .holds
        case (.records?, false): self = .records
        case (_, false):
            guard isNear else { return nil }

            self = .records
        }
    }
}
