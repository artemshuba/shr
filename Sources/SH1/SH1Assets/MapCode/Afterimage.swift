/// How the last picture shines through the next one in a scene, such as the one in which Dahlia throws Cybil back,
/// func_800E3F30 (PAL 0x800e5b48).
///
/// Every function that does so draws the picture on the screen over half of the new one. A pixel of it lets the new one
/// through only once SetDrawStp has marked it, so the first time covers everything.
package enum Afterimage: Sendable, Hashable {
    /// Nothing shows yet, but this picture may be the last one before the function begins.
    case records
    /// The same, and this picture also stays for a later dissolve: step 4 of func_800DE1FC in MAP7_S02.
    case keeps
    /// The last picture stands still.
    case holds
    case blends
    /// The same, while the picture of ``keeps`` still covers a share of the new one, from 0 to 1.
    case dissolves(Float)
    /// At the lighthouse the last picture is darker than it was, func_800D2364, and nothing gets darker than the
    /// brightness screen.
    case fades
    /// The same, but the new picture lies over itself, because the camera has just moved to another place.
    case restarts

    /// - Parameters:
    ///   - last: The one of the picture before.
    ///   - isLeft: Whether the function has drawn the last picture.
    ///   - isNear: Whether a function is at work that can draw it.
    ///   - look: How the lighthouse draws it, or a scene that dissolves. Nil anywhere else.
    ///   - isKept: Whether the picture stays for a dissolve.
    init?(after last: Self?, isLeft: Bool, isNear: Bool, look: Self? = nil, isKept: Bool = false) {
        guard isLeft else {
            guard isNear || last == .records else { return nil }

            self = isKept ? .keeps : .records
            return
        }

        self =
            switch last {
            case nil, .records, .keeps: .holds
            default: look ?? .blends
            }
    }
}
