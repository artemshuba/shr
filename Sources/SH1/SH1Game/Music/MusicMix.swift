/// The volumes that the game sets on a playing song, 0...127.
package struct MusicMix: Sendable, Equatable {
    /// By layer. Entry 0 is unused, because that layer sets ``sequence`` instead.
    package let layers: [Int]
    package private(set) var sequence: Int
    /// The place of the song among those of the map.
    package var song = 0

    package init(layers: [Int], sequence: Int) {
        self.layers = layers
        self.sequence = sequence
    }

    /// - Parameter volume: Q7.
    func scaled(by volume: Int) -> Self {
        var mix = self
        mix.sequence = (sequence * volume) >> 7
        return mix
    }
}
