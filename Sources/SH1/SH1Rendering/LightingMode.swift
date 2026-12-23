/// How the street and its actors are lit.
package enum LightingMode: Hashable {
    /// The authored PS1 colors alone.
    case original
    /// The authored colors with soft shadows, shaded actors and gunfire that lights the street.
    case dynamic
}
