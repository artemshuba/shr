import SH1Assets
import SHCore
import simd

/// Cybil in the café. The scene moves her, and `Cybil_AnimStateUpdate` picks her clip and what she holds.
struct Cybil: Sendable {
    /// `CybilControl_*`.
    enum Control: Sendable {
        /// 1.
        case walks
        /// 5.
        case stands
        /// 6. She draws her pistol and hands it to Harry.
        case offersPistol
        /// 7. She stops him with a shout.
        case shouts
        /// 8. She bars his way.
        case blocks
        /// 9. She gives the pistol away.
        case givesPistol
        /// 10.
        case sitsDown
        /// 11.
        case sits

        fileprivate var clip: SceneClip {
            switch self {
            case .walks:
                SceneClip(keys: 22...49, rate: 20, loops: true, contacts: .init(first: 32, second: 45))
            case .stands: SceneClip(keys: 0...15, rate: 5, loops: true)
            case .offersPistol:
                SceneClip(
                    keys: 80...108, rate: 3, sounds: [.init(key: 92, cue: .pistol)],
                    contacts: .init(first: 83, second: 86))
            case .shouts: SceneClip(keys: 109...122, rate: 10)
            case .blocks: SceneClip(keys: 123...151, rate: 18, sounds: [.init(key: 128, cue: .slam)])
            case .givesPistol: SceneClip(keys: 152...162, rate: 7)
            case .sitsDown: SceneClip(keys: 163...173, rate: 12, sounds: [.init(key: 167, cue: .seat)])
            case .sits: SceneClip(keys: 174...180, rate: 1, loops: true)
            }
        }
    }

    /// The objects of her model that are hands: a left and a right one, each with a second one that holds the pistol.
    private enum Hand {
        static let left = 18, leftPistol = 19, right = 20, rightPistol = 21
        static let empty: Set<Int> = [left, right]
    }

    /// The keys of ``Control/offersPistol`` where the pistol comes out, and where it changes hands.
    private static let drawKey = 91, passKey = 105
    /// Q8(0.5) for her steps and Q8(0.25) for everything else.
    static let stepVolume = 128, soundVolume = 64

    private(set) var control: Control
    private(set) var figure: SceneFigure
    /// The parts of her model that show.
    private(set) var hands = Hand.empty
    var place = SceneTrack.Place.origin
    var isVisible = false

    init(_ control: Control = .stands) {
        self.control = control
        figure = SceneFigure(control.clip)
    }

    mutating func change(to next: Control) {
        control = next
        figure.play(next.clip)
    }

    mutating func advance(seconds: Double) -> SceneFigure.Noise {
        switch control {
        case .offersPistol:
            hands =
                switch figure.key {
                case ..<Self.drawKey: Hand.empty
                case ..<Self.passKey: Hand.empty.union([Hand.rightPistol])
                default: Hand.empty.union([Hand.leftPistol])
                }
        case .givesPistol: hands = Hand.empty
        default: break
        }
        return figure.advance(seconds: seconds)
    }
}
