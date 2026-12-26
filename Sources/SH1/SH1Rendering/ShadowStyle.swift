/// The edges of the shadows in ``LightingMode/dynamic``.
package enum ShadowStyle: String, Codable, Sendable {
    /// Blurred, as under an overcast sky.
    case soft
    /// Sharp, so that they show the angular outlines of the PS1 models.
    case hard
}
