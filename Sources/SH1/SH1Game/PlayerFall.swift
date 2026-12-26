import SHCore
import SH1Assets

/// Harry falls from an edge, or something throws him on his back: PlayerState_FallForward and PlayerState_FallBackward.
enum PlayerFall: Equatable, Sendable {
    case forward, backward

    /// Player_PositionUpdate. How far under his feet the floor has to be, Q12 metres.
    static let drop = 2662
    /// Player_LogicUpdate. Nobody gets up again so far below the ground, in metres.
    static let deadlyDepth: Float = 6.5
    /// HARRY_BASE_ANIM_INFOS[45] and [47]. Harry gets up again at the end of both.
    private static let forwardClip = CombatClip(387...417, 20), backwardClip = CombatClip(418...456, 20)
    private static let linkRate = 30
    /// The keys that the first rows of the two tables belong to.
    private static let firstForwardKey = 379, firstBackwardKey = 418

    /// g_Harry_FallForwardAnimBoxOffsets: the top and the middle of his volume, native Q12.
    private static let forwardBoxes: [SIMD2<Int>] = [
        [-6553, -4505], [-6553, -4505], [-6553, -4505], [-6553, -4505], [-6553, -4505], [-6553, -4505],
        [-6553, -4505], [-6471, -4505], [-6389, -4423], [-6307, -4423], [-6225, -4423], [-6144, -4177],
        [-5898, -4014], [-5611, -4014], [-5324, -3809], [-4300, -2662], [-3850, -2457], [-2949, -2048],
        [-2703, -1884], [-2621, -1720], [-2539, -1638], [-2334, -1474], [-2252, -1310], [-2252, -1474],
        [-2539, -1761], [-2662, -2048], [-2990, -2293], [-3112, -2457], [-3358, -2621], [-3358, -2621],
        [-3522, -2908], [-3768, -3031], [-4096, -3276], [-4751, -3563], [-5488, -3850], [-5898, -3973],
        [-6225, -4136], [-6430, -4218], [-6553, -4505],
    ]
    /// g_Harry_FallBackwardAnimBoxOffsets
    private static let backwardBoxes: [SIMD2<Int>] = [
        [-6553, -4505], [-6553, -4505], [-6471, -4382], [-5816, -4055], [-5816, -4014], [-6103, -4218],
        [-5734, -4177], [-5652, -4014], [-4833, -3072], [-3850, -2007], [-3358, -1638], [-2949, -1515],
        [-2703, -1392], [-2703, -1392], [-2211, -1228], [-2211, -1146], [-2211, -1146], [-2048, -1024],
        [-1966, -1024], [-1966, -1024], [-2457, -1064], [-2826, -1146], [-3112, -1351], [-3440, -1515],
        [-3563, -1515], [-3768, -1597], [-3973, -1966], [-4628, -2744], [-4997, -3072], [-5857, -3850],
        [-6389, -4136], [-6471, -4423], [-6553, -4505], [-6553, -4505], [-6553, -4505], [-6553, -4505],
        [-6553, -4505], [-6553, -4505], [-6553, -4505],
    ]

    var playback: CombatPlayback {
        CombatPlayback(self == .forward ? Self.forwardClip : Self.backwardClip, linkRate: Self.linkRate)
    }

    /// - Parameters:
    ///   - way: Where Harry has gone, 4096 units a turn.
    ///   - facing: Where he looks.
    init(way: Int, facing: Int) {
        let apart = abs((facing & 4095) - (way & 4095))
        self = (1024..<3072).contains(apart) ? .backward : .forward
    }

    /// Harry's inner volume at a key of the fall.
    func body(at key: Int) -> PlayerThrow.Body {
        let boxes = self == .forward ? Self.forwardBoxes : Self.backwardBoxes
        let first = self == .forward ? Self.firstForwardKey : Self.firstBackwardKey
        var body = PlayerThrow.Body.standing
        guard boxes.indices.contains(key - first) else { return body }

        body.top = boxes[key - first].x
        body.middle = boxes[key - first].y
        return body
    }
}
