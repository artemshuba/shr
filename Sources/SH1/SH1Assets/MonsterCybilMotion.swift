/// MONSTER_CYBIL_ANIM_INFOS pairs that Cybil plays in her fight and in the two scenes that can end it. The other pairs
/// belong to the scenes before it.
package enum MonsterCybilMotion: Int, CaseIterable, Sendable {
    case walk = 1
    /// Raises the pistol.
    case aim
    case shoot
    /// Looks at the empty pistol and throws it away.
    case disarm
    /// Reaches for Harry's neck.
    case reach
    /// Strangles him.
    case strangle
    /// Pushes him away, or grabs nothing.
    case letGo
    case strike
    case flinch
    /// Lowers the pistol. It runs backward.
    case lower
    /// Slides off the horse. It runs backward too.
    case dismount
    case ride
    /// The parasite leaves her, and she stays on her knees.
    case suffer = 14
    /// Falls down.
    case collapse
    /// Lies on the floor after the fight.
    case lie
    /// The liquid hits her.
    case recoil
    /// Lies on the floor and breathes.
    case rest = 21
}
