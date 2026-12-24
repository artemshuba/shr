import SH1Assets

/// The music rule of each of the 43 maps, by the source file that its overlay was built from.
enum MapRules {
    static func rule(for map: MapName) -> any MusicRule {
        switch (map.chapter, map.section) {
        case (0, 0): CrashSiteMusic()
        case (0, 1): CafeMusic()
        case (1, 0), (1, 1): SchoolMusic()
        case (1, 2), (1, 3), (1, 4): OtherSchoolMusic()
        case (1, 5): SplitHeadMusic()
        case (1, 6): BoilerRoomMusic()
        case (2, 0), (2, 3): TownMusic()
        case (2, 2), (4, 0), (4, 6): ShoppingMusic()
        case (3, 0), (3, 1), (3, 6): HospitalMusic()
        case (3, _), (4, 4): OtherHospitalMusic()
        case (4, 2), (4, 3), (4, 5): OtherShoppingMusic()
        case (5, 0): SewerMusic()
        case (5, 1): ResortMusic()
        case (6, 0), (6, 2): OtherResortMusic()
        case (6, 3): OtherSewerMusic()
        case (6, 4), (6, 5): AmusementParkMusic()
        case (7, _): NowhereMusic(isFinale: map.section == 3)
        default: RoomsMusic(isLighthouse: map.chapter == 6)
        }
    }
}
