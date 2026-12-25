/// The reverb of the PlayStation sound chip with the ROOM preset, the only one that SH1 selects.
///
/// `SD_InitStruct` calls `SdUtSetReverbType(1)`, and row 1 of `_spu_rev_param` in EUR
/// libsd/smf_tables.h holds the numbers. The formula is from psx-spx, "SPU Reverb Formula".
/// The preset silences the third and fourth echo and never reads what the reflection to the
/// other side writes, so these stages are absent. The left and right sides stay separate.
struct RoomReverb: Sendable {
    /// The registers of one side, as offsets into the buffer.
    private struct Side {
        let reflection, wall, firstEcho, secondEcho, firstPass, secondPass: Int

        /// The registers count units of eight bytes, four samples each.
        init(reflection: Int, wall: Int, firstEcho: Int, secondEcho: Int, firstPass: Int, secondPass: Int) {
            self.reflection = 4 * reflection
            self.wall = 4 * wall
            self.firstEcho = 4 * firstEcho
            self.secondEcho = 4 * secondEcho
            self.firstPass = 4 * firstPass
            self.secondPass = 4 * secondPass
        }
    }

    private static let leftSide = Side(
        reflection: 0x4d6, wall: 0x334, firstEcho: 0x3f0, secondEcho: 0x374, firstPass: 0x1b4, secondPass: 0xb8)
    private static let rightSide = Side(
        reflection: 0x333, wall: 0x1b5, firstEcho: 0x227, secondEcho: 0x1ef, firstPass: 0x136, secondPass: 0x5c)
    private static let firstPassDelay = 4 * 0x7d
    private static let secondPassDelay = 4 * 0x5b
    /// `sd_reverb_area_size[1]` in samples of two bytes.
    private static let bufferLength = 0x26c0 / 2

    /// Volumes, where 0x8000 is one.
    private static let inputVolume = -0x8000
    private static let reflectionVolume = 0x6d80
    private static let wallVolume = 0xba80 - 0x10000
    private static let firstEchoVolume = 0x54b8
    private static let secondEchoVolume = 0xbed0 - 0x10000
    private static let firstPassVolume = 0x5800
    private static let secondPassVolume = 0x5300

    /// Shifts for the way into the half rate and for the way back, where every second sample is zero.
    private static let downShift = 15
    private static let upShift = 14

    private let left = leftSide, right = rightSide
    private var outputVolume: Int
    private var buffer = [Int](repeating: 0, count: bufferLength)
    /// The buffer address, which moves by one sample at each half-rate step.
    private var origin = 0
    private var isStep = false
    private var leftInput = HalfRateFilter(), rightInput = HalfRateFilter()
    private var leftOutput = HalfRateFilter(), rightOutput = HalfRateFilter()

    /// `depth` is the argument of `SdUtSetReverbDepth`, up to 127.
    init(depth: Int) {
        outputVolume = Self.volume(depth)
    }

    /// `SdUtSetReverbDepth`. What echoes already goes on.
    mutating func setDepth(_ depth: Int) { outputVolume = Self.volume(depth) }

    /// Takes one sample of the voices that ask for reverb and returns only the reverb.
    mutating func next(left: Int, right: Int) -> (left: Int, right: Int) {
        leftInput.push(Int(Int16(clamping: left)))
        rightInput.push(Int(Int16(clamping: right)))

        if isStep {
            leftOutput.push(reflect(leftInput.value(shift: Self.downShift), self.left))
            rightOutput.push(reflect(rightInput.value(shift: Self.downShift), self.right))
            origin = (origin + 1) % Self.bufferLength
        } else {
            leftOutput.push(0)
            rightOutput.push(0)
        }
        isStep.toggle()

        return (leftOutput.value(shift: Self.upShift), rightOutput.value(shift: Self.upShift))
    }

    /// One half-rate step of one side.
    private mutating func reflect(_ sample: Int, _ side: Side) -> Int {
        let input = Self.scale(sample, Self.inputVolume)
        let previous = self[side.reflection - 1]
        let bounced = Self.clamp(input + Self.scale(self[side.wall], Self.wallVolume) - previous)
        self[side.reflection] = Self.clamp(Self.scale(bounced, Self.reflectionVolume) + previous)

        let echo =
            Self.scale(self[side.firstEcho], Self.firstEchoVolume)
            + Self.scale(self[side.secondEcho], Self.secondEchoVolume)
        let first = pass(echo, at: side.firstPass, delay: Self.firstPassDelay, volume: Self.firstPassVolume)
        let second = pass(first, at: side.secondPass, delay: Self.secondPassDelay, volume: Self.secondPassVolume)
        return Self.scale(second, outputVolume)
    }

    /// An all-pass filter, which smears the echoes.
    private mutating func pass(_ sample: Int, at offset: Int, delay: Int, volume: Int) -> Int {
        let delayed = self[offset - delay]
        let stored = Self.clamp(sample - Self.scale(delayed, volume))
        self[offset] = stored
        return Self.clamp(Self.scale(stored, volume) + delayed)
    }

    private subscript(offset: Int) -> Int {
        get { buffer[(origin + offset) % Self.bufferLength] }
        set { buffer[(origin + offset) % Self.bufferLength] = newValue }
    }

    private static func volume(_ depth: Int) -> Int { depth << 8 }

    private static func scale(_ sample: Int, _ volume: Int) -> Int {
        (sample * volume) >> 15
    }

    private static func clamp(_ sample: Int) -> Int {
        Int(Int16(clamping: sample))
    }
}
