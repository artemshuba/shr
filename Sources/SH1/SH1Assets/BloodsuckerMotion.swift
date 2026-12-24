/// BLOODSUCKER_ANIM_INFOS pairs that a Bloodsucker plays in the hospital.
///
/// Each of the three worms has keys of its own. Pairs 7 and 14 belong to the ending, whose scene moves the worm.
package enum BloodsuckerMotion: Int, CaseIterable, Sendable {
    /// What a worm does. The raw value is the pair of the first worm.
    package enum Act: Int, Sendable {
        /// Takes in the blood pack once.
        case swallow = 1
        /// Lashes about because Harry is near.
        case thrash = 4
        /// Goes on drinking.
        case feed = 8
        /// Sways and waits.
        case sway = 11
    }

    case firstSwallow = 1, secondSwallow, thirdSwallow
    case firstThrash, secondThrash, thirdThrash
    case firstFeed = 8, secondFeed, thirdFeed
    case firstSway, secondSway, thirdSway

    /// - Parameter worm: 0, 1 or 2.
    package init(_ act: Act, worm: Int) {
        guard let motion = Self(rawValue: act.rawValue + worm) else {
            preconditionFailure("The hospital has three worms.")
        }

        self = motion
    }
}
