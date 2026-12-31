/// Palettes whose repaint needs more than its sheet, such as a fence that has to stay a fence.
///
/// The shader has a function for each. Their coordinates were measured on these very files.
enum PageRepair: Int {
    // The order of `HDRepair` in HDDetail.metal.
    case none, paving, drain, plaster, trail, wire, grille, stainedWire, tornMesh
    case doorPanel, siding, stucco, shopWall, townPlaster

    private static let pavingSheet = "THRWAY2F-v1.png", wireSheet = "THRWAY2B-v1.png"

    /// Another sheet that the palette takes its grain or its strands from.
    var donor: String? {
        switch self {
        case .paving, .drain: Self.pavingSheet
        case .wire: Self.wireSheet
        default: nil
        }
    }

    /// Whether the repaint cuts the holes, in place of the transparency of the disc.
    var cutsHoles: Bool {
        switch self {
        case .trail, .wire, .grille, .stainedWire, .tornMesh: true
        case .none, .paving, .drain, .plaster, .doorPanel, .siding, .stucco, .shopWall, .townPlaster: false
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
            default: .none
            }
    }
}
