/// How the storeroom finds the worms.
enum BloodsuckerSpawn: Sendable {
    case hungry
    /// The event with the blood pack has just put them into control 4.
    case bloodPack
    /// Harry returns later. EventFlag_250
    case fed
}
