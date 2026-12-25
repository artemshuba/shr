/// The functions of the main program that SHR knows when a map calls them, by their address in SLES-01514.
package enum SharedFunction: UInt32, Sendable {
    // What an event shows.
    case messageWithSound = 0x8008_6bc8
    case picture = 0x8008_6d4c
    case messageOverPicture = 0x8008_6f40
    case messageOverDimmedPicture = 0x8008_7120
    case itemTake = 0x8008_7398
    case commonItemTake = 0x8008_75dc
    case paperMapTake = 0x8008_76d4
    case itemRemove = 0x8004_e764

    // What a map puts into the world.
    case modelName = 0x8003_c340
    case addObject = 0x8003_c374
    case lightPresets = 0x8003_e7b4
    case flashlightOff = 0x8003_e724
    case surfacesOn = 0x8006_9414
    case surfacesOff = 0x8006_942c

    /// The song that the map starts with.
    case songChange = 0x8003_5d24

    // Enemies.
    case spawn = 0x8008_8958
    case spawnFlags = 0x8008_8bd4
    case spawnPosition = 0x8008_8c14

    // Mathematics, which needs an answer.
    case sine = 0x8009_6458
    case cosine = 0x8009_6478
    case squareRoot = 0x8009_6b34
    case arcTangent = 0x8009_9f84
}
