/// Palettes whose repaint needs more than its sheet, such as a fence that has to stay a fence.
///
/// The shader has a function for each. Their coordinates were measured on these very files.
enum PageRepair: Int {
    // The order of `HDRepair` in HDDetail.metal.
    case none, paving, drain, plaster, trail, wire, grille, stainedWire, tornMesh
    case doorPanel, siding, stucco, shopWall, townPlaster
    case shutter, timber, decal, hubcap, gateMesh, fenceMesh
    case cliffMesh, brokenRoad, parapet, patrolBadge, roadBreak, patrolDoor, counter

    private static let pavingSheet = "THRWAY2F-v1.png", wireSheet = "THRWAY2B-v1.png"
    private static let patrolSheet = "THR6402H-cross-v2.png"
    /// The panels of these have the same wire and the same place for a notice.
    private static let fenceSheets: Set = [
        "THR5701F-west-v1.png", "THR3501F-next-v2.png", "THR3801F-next-v2.png", "THR3901F-next-v2.png",
        "THR6201F-next-v2.png",
    ]

    /// The palette of the crest on the patrol car. The doors paint it, so it takes their palettes as well.
    static let crestPalette = 7
    private static let doorPalettes: Set = [0, 8]

    /// Another sheet that the palette takes its grain or its strands from.
    var donor: String? {
        switch self {
        case .paving, .drain: Self.pavingSheet
        case .wire: Self.wireSheet
        default: nil
        }
    }

    /// Whether the palette fades into the repainted road.
    var needsRoad: Bool { self == .brokenRoad || self == .roadBreak }

    /// The palettes that the sheet must have too, or the repair leaves a hole.
    var companions: Set<Int> {
        switch self {
        case .patrolDoor, .patrolBadge: Self.doorPalettes.union([Self.crestPalette])
        default: []
        }
    }

    /// Whether the repaint cuts the holes, in place of the transparency of the disc.
    var cutsHoles: Bool {
        switch self {
        case .trail, .wire, .grille, .stainedWire, .tornMesh, .gateMesh, .fenceMesh, .cliffMesh, .patrolBadge: true
        default: false
        }
    }

    /// - Parameter isTown: Whether the map is the old town. Its repairs are measured in the world too.
    init(file: String, palette: Int, isTown: Bool) {
        self =
            switch (file, palette) {
            case (Self.wireSheet, 3): .paving
            case (Self.pavingSheet, 7): .drain
            case ("THRWAY5A-v1.png", 2): .plaster
            case ("THRWAY1-v1.png", 1): .trail
            case (Self.wireSheet, 4), ("THRWAY4A-v1.png", 4): .wire
            case ("THRWAY6A-v1.png", 2): .grille
            case ("THRWAY6A-v1.png", 6): .stainedWire
            case ("THRWAY6A_mesh-v1.png", 3): .tornMesh
            case ("THR1601F-v1.png", 0) where isTown: .doorPanel
            case ("THR0002F-v1.png", 2) where isTown: .siding
            case ("THR4001F-v1.png", 0) where isTown: .stucco
            case ("THR3301F-v3.png", 7) where isTown: .shopWall
            case ("THR4101F-next-v2.png", 3) where isTown: .townPlaster
            case ("THR0004F-v1.png", 1) where isTown: .shutter
            case ("THR0002F-v1.png", 1) where isTown: .timber
            case ("THR0702H-cross-v3.png", 0) where isTown: .decal
            case ("THR1401F-next-v2.png", 8...10) where isTown: .decal
            case ("THR3501H-next-v2.png", 2) where isTown: .hubcap
            case ("THR2201F-v1.png", 0) where isTown: .gateMesh
            case (_, 0) where isTown && Self.fenceSheets.contains(file): .fenceMesh
            case ("THR3601F-west-v1.png", 4) where isTown: .cliffMesh
            case ("THR3201F-west-v3.png", 0) where isTown: .brokenRoad
            case ("THR6401F-west-v1.png", 1) where isTown: .parapet
            case ("THR4801F-cross-v1.png", 2) where isTown: .roadBreak
            case (Self.patrolSheet, Self.crestPalette) where isTown: .patrolBadge
            case (Self.patrolSheet, _) where isTown && Self.doorPalettes.contains(palette): .patrolDoor
            default: .none
            }
    }
}
