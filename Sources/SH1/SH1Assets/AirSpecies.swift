/// The two characters that AirScreamer_Update moves. MAP4_S02 and MAP6_S00 spawn Night Flutters. All five PAL
/// overlays hold the same instructions, so the character ID alone tells them apart.
package enum AirSpecies: CaseIterable, Sendable {
    case airScreamer, nightFlutter

    /// `e_CharaId`
    package var character: Int { self == .airScreamer ? 2 : 3 }
}
