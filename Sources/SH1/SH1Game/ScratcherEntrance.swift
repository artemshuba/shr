import SH1Assets

/// HangedScratcher_Control_14: it comes out of the wall, out of the water or down from the ceiling while a scene shows it.
struct ScratcherEntrance: Sendable {
    struct Sound: Sendable, Equatable {
        let cue: CombatCue
        /// Native Q12
        let place: SIMD3<Int>
    }

    /// A clip that lands on the floor, and how far in front of the enemy it does, Q12 metres to the north.
    private struct Landing {
        let keys: ClosedRange<Int>
        let north: Int
    }

    /// Q8(0.5)
    static let volume = 128
    /// `FloorType_11`
    private static let water = 11
    /// The clips of ``ScratcherSpawn/fromWall``, ``ScratcherSpawn/fromWater`` and ``ScratcherSpawn/fromCeiling``.
    private static let landings = [
        Landing(keys: 42...44, north: 0), Landing(keys: 84...86, north: 2457), Landing(keys: 94...96, north: -4096),
    ]
    /// It is under water at the first key, and then it breaks the surface.
    private static let hiddenKey = 51, surfaceKeys = 52...54
    /// Q12(0.5) down and Q12(1.5) north.
    private static let surface = SIMD3(0, 2048, 6144)

    /// HangedScratcherFlag_7: the scene has let it go.
    var isReleased = false
    private(set) var isHidden = false
    /// HangedScratcherFlag_6 and HangedScratcherFlag_8. Each of them sounds once.
    private var hasLanded = false, hasSurfaced = false

    /// - Parameter material: The floor at a place on the map, native Q12.
    mutating func advance(key: Int, at place: SIMD3<Int>, material: (SIMD2<Int>) -> Int) -> [Sound] {
        isHidden = key == Self.hiddenKey
        var sounds = [Sound]()
        if !hasLanded, let landing = Self.landings.first(where: { $0.keys.contains(key) }) {
            hasLanded = true
            let spot = place &+ [0, 0, landing.north]
            let isWet = material([spot.x, spot.z]) == Self.water
            sounds.append(Sound(cue: isWet ? .clawSplash : .clawLanding, place: spot))
        }
        if !hasSurfaced, Self.surfaceKeys.contains(key) {
            hasSurfaced = true
            sounds.append(Sound(cue: .clawSurface, place: place &+ Self.surface))
        }
        return sounds
    }
}
