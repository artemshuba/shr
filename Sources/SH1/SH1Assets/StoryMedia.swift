import Foundation

/// The movie and the voices of a map.
package struct StoryMedia: Sendable {
    /// 150 sectors per second, ten slots per frame.
    package static let fps = 15
    private static let slotsPerFrame = 10
    private static let frameSize = (width: 320, height: 208)
    /// The channel of the sound between the pictures, and its format: Mode 2 Form 2 audio, 4-bit stereo.
    private static let soundtrack = (channel: 1, submode: 0x64, coding: 1)

    /// Compressed pictures, kept so until presentation.
    package let frames: [Data]
    /// What the movie sounds like, or nil for a silent one.
    package let soundtrack: Data?
    /// In the order of the commands of the map.
    package let voices: [Data]

    /// - Parameters:
    ///   - movie: The first sector of the movie and its pictures.
    ///   - commands: What the map passes to SD_Call for its voices.
    ///   - dialogue: The first sector of the stream with the voices.
    init(movie: (sector: Int, frames: Int), commands: [Int], dialogue: Int, read: (Int) throws -> Data) throws {
        var pictures = [Data](), sound = StereoXA()
        for frame in 0..<movie.frames {
            var bytes = Data()
            var length = 0, chunks = 0, next = 0
            for slot in 0..<Self.slotsPerFrame {
                let sector = try read(movie.sector + frame * Self.slotsPerFrame + slot)
                guard sector.u8(2) == 0x48 else {
                    if Self.isSoundtrack(sector) { try sound.append(sector) }
                    continue
                }
                guard sector.u32(4) == 0x8001_0160, sector.u32(12) == frame + 1, sector.u16(8) == next,
                    sector.u16(20) == Self.frameSize.width, sector.u16(22) == Self.frameSize.height,
                    sector.u16(30) == 2
                else { throw FormatError("Invalid video sector.") }

                if next == 0 {
                    length = sector.u32(16)
                    chunks = sector.u16(10)
                }
                bytes.append(sector[36..<2052])
                next += 1
            }
            guard length >= 8, length <= bytes.count, next == chunks else {
                throw FormatError("Incomplete video frame.")
            }

            pictures.append(bytes.prefix(length))
        }
        frames = pictures
        soundtrack = sound.isSilent ? nil : sound.wave
        voices = try commands.map { command in
            guard let clip = VoiceClip(command: command) else { throw FormatError("Unknown dialogue command.") }

            return try Self.voice(clip, from: dialogue, read: read)
        }
    }

    private static func isSoundtrack(_ sector: Data) -> Bool {
        sector.u8(1) == soundtrack.channel && sector.u8(2) & 0x7f == soundtrack.submode
            && sector.u8(3) == soundtrack.coding
    }

    private static func voice(_ clip: VoiceClip, from start: Int, read: (Int) throws -> Data) throws -> Data {
        var decoder = StereoXA()
        for offset in stride(from: clip.sector, to: VoiceClip.streamLength, by: VoiceClip.channels) {
            let sector = try read(start + offset)
            guard sector.u8(0) == clip.file, sector.u8(1) == clip.channel, sector.u8(2) & 0x7f == 0x64,
                sector.u8(3) == 1
            else { throw FormatError("Invalid voice XA sector.") }

            try decoder.append(sector)
            if sector.u8(2) & 0x80 != 0 { return decoder.wave }
        }
        throw FormatError("Missing XA end marker.")
    }
}
