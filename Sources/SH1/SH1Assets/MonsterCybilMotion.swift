/// MONSTER_CYBIL_ANIM_INFOS pairs that Cybil plays in her fight and after it. The other pairs belong to scenes that do
/// not play in it.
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
    /// Lies on the floor after the fight.
    case lie = 16
}
