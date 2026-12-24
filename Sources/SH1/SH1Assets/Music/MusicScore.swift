import Foundation
import SHCore

/// A KDT1 sequence, Konami's packed form of a multitrack MIDI file.
///
/// EUR libsd/smf_mid.c: `readheader`, `midi_file_out`, `readtrack2` and `delta_time_conv`.
/// The original converts each delay while it plays. The rounding left over from one delay
/// carries into the next within a track, and a loop restores it, so it can be done once here.
package struct MusicScore: Sendable {
    /// "KDT1", then the size, division and track count, then one 16-bit size for each track.
    private enum Header {
        static let magic = Data("KDT1".utf8)
        static let size = 4
        static let division = 8
        static let trackCount = 12
        static let trackSizes = 16
        static let mostTracks = 32
    }

    /// Commands above the notes, without the high bit. All others are MIDI controllers.
    private enum Command {
        static let channel = 0x46
        static let tempo = 0x47
        static let pitchBend = 0x48
        static let program = 0x49
        static let noteOff = 0x4a
        static let noteOffAndMore = 0x4b
        static let end = 0x7f
    }

    private enum Controller {
        static let modulation = 0x01
        static let dataEntry = 0x06
        static let volume = 0x07
        static let pan = 0x0a
        static let expression = 0x0b
        static let wide = 0x0f
        static let reverb = 0x5b
        static let parameterLow = 0x62
        /// NRPN MSB. Its values 20 and 30 mark a loop.
        static let parameterHigh = 0x63
        static let beat = 0x76
    }

    private static let loopStart = 20
    private static let loopEnd = 30
    /// Divisions of 384 and 480 units a quarter play in steps of four units.
    private static let unitsPerStep = 4
    /// The original keeps a delay in 16 bits, `mf_delta_time_1C`, and drops the rest. The loop
    /// of B.KDT is marked 115206 units after its start, so it returns after 49670 units,
    /// 54 seconds into a piece of 125.
    private static let longestDelay = 0xffff
    private static let supportedDivisions: Set<Int> = [384, 480]

    package let tracks: [[MusicEvent]]
}

extension MusicScore {
    package init(_ data: Data) throws {
        try data.check(0, Header.trackSizes)
        guard data.starts(with: Header.magic) else { throw FormatError("Not a KDT1 sequence.") }
        guard Self.supportedDivisions.contains(data.u32(Header.division)) else {
            throw FormatError("Unsupported KDT division.")
        }

        let count = data.u32(Header.trackCount)
        guard (1...Header.mostTracks).contains(count) else { throw FormatError("Invalid KDT track count.") }

        var offset = Header.trackSizes + 2 * count
        try data.check(0, offset)
        let sizes = (0..<count).map { data.u16(Header.trackSizes + 2 * $0) }
        guard offset + sizes.reduce(0, +) == data.u32(Header.size) else { throw FormatError("Invalid KDT size.") }

        tracks = try sizes.map { size in
            try data.check(offset, size)
            defer { offset += size }
            return try Self.track(in: data, at: offset, size: size)
        }
    }

    private static func track(in data: Data, at offset: Int, size: Int) throws -> [MusicEvent] {
        var reader = Reader(data: data, position: offset, end: offset + size)
        var events = [MusicEvent]()
        var wait = try reader.steps()
        var note = 0

        while true {
            let command = try reader.byte()
            var action: MusicEvent.Action?
            // The high bit of the last byte says that another event follows without a delay.
            var continues = false

            switch command & 0x7f {
            case _ where command & 0x80 == 0:
                let value = try reader.byte()
                let velocity = value & 0x7f
                note = command
                continues = value & 0x80 != 0
                action = velocity == 0 ? .noteOff(note: note) : .noteOn(note: note, velocity: velocity)
            case Command.noteOff:
                action = .noteOff(note: note)
            case Command.noteOffAndMore:
                action = .noteOff(note: note)
                continues = true
            case Command.end:
                _ = try reader.byte()
                guard reader.isAtEnd else { throw FormatError("Data after the end of a KDT track.") }
                return events
            case let kind:
                let value = try reader.byte()
                continues = value & 0x80 != 0
                action = try Self.action(kind, value: value & 0x7f)
            }

            if let action {
                events.append(MusicEvent(wait: wait, action: action))
                wait = 0
            }
            // A skipped command leaves its delay to the next event of the track.
            if !continues { wait += try reader.steps() }
        }
    }

    private static func action(_ kind: Int, value: Int) throws -> MusicEvent.Action? {
        switch kind {
        case Command.channel: .channel(value & 0x0f)
        case Command.tempo: .tempo(value * 2 + 2)
        case Command.pitchBend: .pitchBend(value)
        case Command.program: .program(value)
        // No score sets a speed for the vibrato, controller 2, so its depth stays at zero.
        case Controller.modulation: .refreshPitch
        case Controller.volume: .volume(value)
        // `control_change` keeps the leftmost position at 1.
        case Controller.pan: .pan(max(1, value))
        case Controller.expression: .expression(value)
        case Controller.wide: .wide(value != 0)
        case Controller.reverb: .reverb(reverb(value))
        case Controller.parameterHigh where value == loopStart: .loopStart
        case Controller.parameterHigh where value == loopEnd: .loopEnd
        // The beat counter drives no sound. SH1 writes the parameters 0x10/15 and 0x10/16,
        // which `smf_data_entry` ignores.
        case Controller.parameterHigh, Controller.parameterLow, Controller.dataEntry, Controller.beat: nil
        default: throw FormatError("Unsupported KDT controller \(kind).")
        }
    }

    /// `rev_depth_24` in `key_on`.
    private static func reverb(_ value: Int) -> MusicEvent.Reverb {
        switch value {
        case 0: .byTone
        case 1: .off
        default: .on
        }
    }
}

private extension MusicScore {
    /// Reads one track without crossing into the next.
    struct Reader {
        let data: Data
        var position: Int
        let end: Int
        private var remainder = 0

        init(data: Data, position: Int, end: Int) {
            self.data = data
            self.position = position
            self.end = end
        }

        var isAtEnd: Bool { position == end }

        mutating func byte() throws -> Int {
            guard position < end else { throw FormatError("Unterminated KDT track.") }
            defer { position += 1 }
            return data.u8(position)
        }

        /// A MIDI variable-length delay in sequencer steps.
        mutating func steps() throws -> Int {
            var units = 0
            var byte = 0
            repeat {
                byte = try self.byte()
                units = (units << 7 | byte & 0x7f) & longestDelay
            } while byte & 0x80 != 0
            guard units != 0 else { return 0 }

            units += remainder
            remainder = units % unitsPerStep
            return units / unitsPerStep
        }
    }
}
