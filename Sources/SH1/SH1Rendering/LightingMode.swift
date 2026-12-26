/// How the street and its actors are lit.
package enum LightingMode: String, Codable, Sendable {
    /// The authored PS1 colors alone.
    case original
    /// The authored colors with shadows, shaded actors and gunfire that lights the street.
    case dynamic
    /// Atomic standard materials and distance fog throughout the streets.
    case enhanced
}
