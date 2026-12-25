/// What the functions of a map make of its world, as long as nothing changes.
package struct MapSurroundings: Sendable, Equatable {
    package var objects = [PlacedObject]()
    /// The light with the flashlight off and on, by numbers of WORLD_ENV_PRESETS. Nil if the map leaves it alone.
    package var lights: SIMD2<Int>?
    /// The light that ``lights`` goes over to. Nil while it stays.
    package var nextLights: SIMD2<Int>?
    /// The lamp that takes the place of Harry's flashlight. Its environment follows from ``lights``.
    package var lamp: MapLamp?
    /// Which of the switchable surfaces are there. The first bit belongs to the map itself.
    package var surfaces = 1
    /// Whether the map puts the flashlight out.
    package var turnsFlashlightOff = false
    /// The event flags that the functions change on their own.
    package var setFlags = Set<Int>(), clearedFlags = Set<Int>()
    /// The calls that SHR does not know, by their addresses.
    package var unknownCalls = Set<UInt32>()

    package init() {}
}
