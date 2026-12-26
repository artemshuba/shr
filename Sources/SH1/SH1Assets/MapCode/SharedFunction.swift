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
    case message = 0x8003_5ed0

    // Files, which SHR reads as it needs them.
    case readPicture = 0x8001_0f7c
    case seekFile = 0x8001_0f14
    case waitForFiles = 0x8001_0eac
    case areFilesLoaded = 0x8001_0e64
    case loadItemModel = 0x8005_351c
    case prepareItemModel = 0x8005_4418

    // Pictures in the place of the world.
    case drawPicture = 0x8003_0d10
    case blendPictures = 0x8003_1040
    case drawFlatPicture = 0x8003_1320
    case setScreen = 0x8003_1c8c
    case swapBuffers = 0x8009_4ba8
    case waitForDrawing = 0x8001_8458
    case putImage = 0x8001_8704
    case keepImage = 0x8001_8764
    case drawPaperMap = 0x8006_8d64
    case drawMarks = 0x8006_88cc
    case drawHarryOnMap = 0x8006_73cc
    case drawFrames = 0x8008_7f50

    // Things.
    case turnItem = 0x8005_44ec
    case addItem = 0x8005_46c0
    case showWeapon = 0x8003_ca64
    case hideWeapon = 0x8003_ca84
    /// Harry's hand opens around nothing, or closes around a weapon.
    case changeHand = 0x8003_d7c8
    case windDownWeapon = 0x8004_be1c
    case keepAutosave = 0x8003_9ab8

    // The camera.
    case cameraFlags = 0x8008_07dc
    case cameraTarget = 0x8008_0810
    case cameraEye = 0x8008_08a0
    case releaseCamera = 0x8008_0ab4

    // Sounds.
    case soundCall = 0x8004_54c0
    case plainSound = 0x8004_5a8c
    case adjustSound = 0x8004_5e04
    case stopSound = 0x8004_6350
    case soundBalance = 0x8004_049c
    case placedSound = 0x8005_d6a0
    case stepSound = 0x8005_d7c8
    case adjustPlacedSound = 0x8005_d890
    // The controller shakes.
    case rumble = 0x8008_9098  // Vibration_RumbleStrength
    case shake = 0x8008_8e84  // Vibration_Play
    case shakeWithStrength = 0x8008_8ebc  // Vibration_PlayStrength
    case shakeForLanding = 0x8008_9050  // Vibration_LandingRumble
    case shakeHard = 0x8008_90bc  // Vibration_StrongRumble
    case shakeOnce = 0x8008_90e0  // Vibration_Rumble

    // The floor and Harry's body.
    case floorSurface = 0x8006_95e0
    case turnBones = 0x8009_6a54
    case moveBones = 0x8004_411c

    // What a map puts into the world.
    case modelName = 0x8003_c340
    case addObject = 0x8003_c374
    case lightPresets = 0x8003_e7b4
    case lightChange = 0x8003_e950
    case flashlightOn = 0x8003_e6fc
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
