/// The nine sounds of one puppet, by the original's index.
enum PuppetCry: Int, Sendable {
    /// Its slash has reached Harry.
    case triumph
    /// The two cries of its fits. A stagger and a fall repeat the second.
    case moan, groan
    case cut, bruise, shot
    /// Two footsteps and what a slash drags along follow from the animation key.
    case drag, leftFoot, rightFoot

    /// Attack IDs from here on belong to guns. Below, every melee weapon has three rows this far apart.
    private static let firstShot = 32, rowStride = 10

    /// g_PuppetNurseHurtSfxIdxs. The type of the weapon row picks the cry. Chainsaw and drill have none.
    init?(hitBy attack: Int) {
        switch attack {
        case Self.firstShot...: self = .shot
        default:
            switch attack % Self.rowStride {
            case 1, 4, 8, 9: self = .bruise  // pipe, hammer, kick, stomp
            case 2, 5: return nil  // drill, chainsaw
            default: self = .cut
            }
        }
    }
}
