/// What a map triangle is made of, as far as a bullet is concerned. The disc has no such field.
package enum MapSurface: Sendable {
    /// Walls, roads and soil.
    case masonry
    /// Vehicles and street furniture.
    case metal
    /// Tree trunks.
    case wood

    /// Shared models of `THR_GLB.PLM`: traffic lights, no-parking signs, lamps, stop signs, hydrants and bins.
    private static let metalModels: Set<String> = [
        "THR0034", "THR0036", "THR0037", "THR0038", "THR0039", "THR0041", "THR0042",
    ]
    /// The poles beside the shops and the street name plates.
    private static let metalPrefixes = ["THR60P_", "THR24P_", "SIGN"]
    /// Pages that hold only vehicles.
    private static let vehicleTextures: Set<String> = ["THR5802H", "THR6002H", "THRB502H"]

    init(model: String, texture: String) {
        if model.hasPrefix("TREE") {
            self = .wood
        } else if Self.metalModels.contains(model) || Self.vehicleTextures.contains(texture)
            || Self.metalPrefixes.contains(where: model.hasPrefix)
        {
            self = .metal
        } else {
            self = .masonry
        }
    }
}
