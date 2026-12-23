/// What the mods add to the shaders of the street. They are part of the source that is compiled at the start.
struct SurfaceShaders {
    var detail: SurfaceDetail?
    var layer: SurfaceLayer?

    /// Defines the functions that `StreetSurface.metal` calls. Without mods, nothing reaches the shader.
    var source: String {
        [
            detail.map { $0.source + "\n#define STREET_DETAIL \($0.function)" },
            layer.map { $0.source + "\n#define STREET_LAYER \($0.function)" },
        ].compactMap { $0 }.joined(separator: "\n")
    }
}
