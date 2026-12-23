/// The volumes that the game sets on a playing song, 0...127.
package struct MusicMix: Sendable, Equatable {
    /// By layer. Entry 0 is unused, because that layer sets ``sequence`` instead.
    package let layers: [Int]
    package let sequence: Int

    package init(layers: [Int], sequence: Int) {
        self.layers = layers
        self.sequence = sequence
    }
}
