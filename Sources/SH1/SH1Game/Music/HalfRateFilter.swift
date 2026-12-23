/// The low-pass filter between the 44.1 kHz mix and the reverb, which runs at half that rate.
///
/// Source: psx-spx, "Reverb Buffer Resampling". The filter has 39 symmetric taps. Apart from
/// the middle one, every second tap is zero.
struct HalfRateFilter: Sendable {
    private static let length = 39
    private static let middle = length / 2
    private static let middleWeight = 0x4000
    /// Taps at the odd distances 1, 3 and so on up to 19 from the middle.
    private static let sideWeights = [0x2806, -0xb90, 0x534, -0x268, 0x10a, -0x67, 0x23, -0xa, 2, -1]

    private let weights = sideWeights
    /// Two copies of the last samples, so that a full window is always contiguous.
    private var samples = [Int](repeating: 0, count: 2 * length)
    /// The start of the window, which is its oldest sample.
    private var start = 0

    mutating func push(_ sample: Int) {
        samples[start] = sample
        samples[start + Self.length] = sample
        start = (start + 1) % Self.length
    }

    /// The filtered sample at the middle of the window. The weights add up to 1 << 15.
    func value(shift: Int) -> Int {
        let middle = start + Self.middle
        var sum = samples[middle] * Self.middleWeight
        for (index, weight) in weights.enumerated() {
            let distance = 2 * index + 1
            sum += weight * (samples[middle - distance] + samples[middle + distance])
        }
        return Int(Int16(clamping: sum >> shift))
    }
}
