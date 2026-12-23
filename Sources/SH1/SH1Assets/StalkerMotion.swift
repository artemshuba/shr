/// STALKER_ANIM_INFOS pairs that a Stalker plays in a fight. It lies in
/// one of three poses: on its back, on its front, or thrown off Harry.
///
/// Pairs 6, 16 and 29 are empty. Pairs 14, 15, 46 and 47 belong to
/// scenes, 28 to an idle spawn. None of them has collision rows.
package enum StalkerMotion: Int, CaseIterable, Sendable {
    /// Hits while it gets up from its back. The names tell how far up it was.
    case relapseLow = 1, relapseHigh, relapseMiddle
    /// Hits while it gets up from its front.
    case relapseFrontLow, relapseFrontHigh
    case swipe = 7
    /// The hold on Harry's legs, from behind and from the front.
    case holdBehind, holdFront
    case shakenOff, riseBack, riseFront, riseThrown
    case downFront = 17, downThrown
    case dieFront, dieThrown, dieBack
    case recoilFront, recoilBehind
    case fallBack, fallFront, downBack, stand
    case walk = 30
    case deadBack, deadFront, deadThrown
    case grabFront, grabBehind, letGo
    /// The end of the stride before a swipe.
    case finishStride
    case hitBack, hitFront, hitThrown
    /// A hit from behind that links to fallFront.
    case buckle
    /// The same keys as the first three pairs, for hits from behind.
    case relapseLowBehind, relapseMiddleBehind, relapseHighBehind
    /// riseThrown played backwards.
    case sinkThrown

    /// Pairs whose first key moves with StalkerClock.entry.
    package var entersMidway: Bool {
        switch self {
        case .relapseLow, .relapseMiddle, .relapseFrontLow, .relapseFrontHigh, .swipe, .fallBack,
            .relapseLowBehind, .relapseMiddleBehind:
            true
        default: false
        }
    }
}
