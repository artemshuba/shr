/// What a map asks of its music at one update: the layers to hear and how fast to reach them.
struct MusicCue: Sendable, Equatable {
    /// Layers 1...7. The rest fade out.
    let layers: Set<Int>
    /// Q12 volume a second for a fade out. A fade in takes half the time.
    let fadeSpeed: Int
}

extension MusicCue {
    /// The event flag that brings in each layer of MAP0_S00. The table is at 0x15d04 of the PAL overlay.
    ///
    /// Flag 3 follows the movie. Boxes on the way to the courtyard set flags 20...23, rows 34...37.
    /// Only the nightmare sets flag 24, and SHR cannot reach it yet.
    static let crashSiteFlags = [1: 3, 2: 20, 3: 22, 4: 23, 5: 21, 6: 24]
    private static let firstBoxFlag = 20
    private static let lastBoxFlag = 23
    /// Q12(0.1) and Q12(0.3).
    private static let slowFade = 409
    private static let quickFade = 1228

    /// `Map_RoomBgmInit` of MAP0_S00 for a living Harry. The branch for his death also clears
    /// flag 20. No story scene in SHR can kill him.
    static func crashSite(flags: Set<Int>) -> MusicCue {
        guard !flags.contains(lastBoxFlag) || flags.contains(firstBoxFlag) else {
            return MusicCue(layers: [], fadeSpeed: quickFade)
        }

        let layers = crashSiteFlags.filter { flags.contains($0.value) }.keys
        return MusicCue(layers: Set(layers), fadeSpeed: slowFade)
    }
}
