/// SPLIT_HEAD_ANIM_INFOS pairs that the Split Head plays. No code of the map starts pairs 5 and 6.
package enum SplitHeadMotion: Int, CaseIterable, Sendable {
    /// Lifts the open head and roars.
    case roar = 1
    /// Opens the head and snaps it shut. Its rate follows the difficulty.
    case bite
    case headbutt
    /// The open head takes a hit.
    case stagger
    case die = 7
    /// Dies out of a bite, with the head open.
    case dieOpen
    /// Steps back before it roars again. The code computes its rate.
    case retreat
    case stand
    /// The code computes its rate, which is negative for steps back.
    case walk
    case lie
    case lieOpen
    /// Holds Harry in the closed jaws.
    case swallow
}
