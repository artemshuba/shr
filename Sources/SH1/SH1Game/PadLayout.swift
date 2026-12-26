/// How the buttons of a controller are laid out. ``PadMap`` says what each of them does.
package enum PadLayout: String, CaseIterable, Sendable {
    /// The buttons of the original, which the player can change in its options.
    case original
    /// Custom. The triggers aim and attack, and running leaves the right thumb on the camera.
    /// View opens the inventory, and up on the D-pad the paper map.
    case modern
}
