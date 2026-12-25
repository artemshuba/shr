import Foundation
import simd

/// A scripted scene of the disc: where its camera and its characters are at every moment.
///
/// EUR bodyprog/chara/dms.c. Moments are Q12 pictures of the scene. A file leaves out the pictures where nothing
/// moves, so the camera and every character have their own keys.
package struct SceneTrack: Sendable {
    package struct Shot: Sendable {
        package let eye, target: SIMD3<Float>
        /// The projection distance for `vcChangeProjectionValue`.
        package let projection: Float

        package init(eye: SIMD3<Float>, target: SIMD3<Float>, projection: Float) {
            self.eye = eye
            self.target = target
            self.projection = projection
        }
    }

    package struct Place: Sendable {
        package static let origin = Place(position: .zero, yaw: 0, pitch: 0)

        package let position: SIMD3<Float>
        package let yaw, pitch, roll: Float

        package init(position: SIMD3<Float>, yaw: Float, pitch: Float, roll: Float = 0) {
            self.position = position
            self.yaw = yaw
            self.pitch = pitch
            self.roll = roll
        }
    }

    /// Pictures that all show one key.
    private struct Hold {
        let frames: ClosedRange<Int>
        let key: Int
    }

    private struct Track<Key: Sendable>: Sendable {
        let keys: [Key]
        let holds: [Hold]

        /// `Dms_KeyframeIdxGet`.
        func key(at frame: Int) -> Key {
            var index = frame
            for hold in holds {
                guard frame >= hold.frames.lowerBound else { break }

                if hold.frames.contains(frame) {
                    index = hold.key
                    break
                }
                index -= hold.frames.count - 1
            }
            return keys[min(max(0, index), keys.count - 1)]
        }
    }

    /// Where the header keeps its tables.
    private enum Offset {
        static let characterCount = 1, segmentCount = 2, segments = 8, origin = 12, characters = 24, camera = 28
        static let end = 44
    }

    private enum Size {
        static let segment = 4, entry = 16, hold = 6, character = 12, camera = 16
    }

    /// Names of characters are compared by their first letters only.
    private static let nameLength = 4

    /// The last picture of each run, which has nothing to blend with after it, and whether it is the only one.
    private let ends: [Int: Bool]
    private let camera: Track<Shot>
    private let characters: [String: Track<Place>]

    init(_ data: Data) throws {
        try data.check(0, Offset.end)
        let segments = data.u32(Offset.segments), entries = data.u32(Offset.characters)
        let segmentCount = data.u8(Offset.segmentCount), characterCount = data.u8(Offset.characterCount)
        try data.check(segments, segmentCount * Size.segment)
        try data.check(entries, characterCount * Size.entry)

        var ends = [Int: Bool]()
        for segment in 0..<segmentCount {
            let start = data.u16(segments + segment * Size.segment)
            let count = data.u16(segments + segment * Size.segment + 2)
            guard count > 0 else { throw FormatError("Empty scene segment.") }

            // The search stops at the first segment that fits.
            if ends[start + count - 1] == nil { ends[start + count - 1] = count == 1 }
        }
        self.ends = ends

        let origin = SIMD3((0..<3).map { Float(data.i32(Offset.origin + $0 * 4)) })
        camera = try Self.track(data, at: Offset.camera, keySize: Size.camera) { key in
            guard data.i16(key + 14) > 0 else { throw FormatError("Invalid scene projection.") }

            return Shot(
                eye: Self.point(data, at: key, origin: origin), target: Self.point(data, at: key + 6, origin: origin),
                projection: Float(data.i16(key + 14)))
        }
        var characters = [String: Track<Place>]()
        for index in 0..<characterCount {
            let entry = entries + index * Size.entry
            // Zeros fill up a shorter name.
            let name = String(decoding: data[entry + 4..<entry + 4 + Self.nameLength].filter { $0 != 0 }, as: UTF8.self)
            characters[name] = try Self.track(data, at: entry, keySize: Size.character) { key in
                Place(
                    position: Self.point(data, at: key, origin: origin),
                    yaw: Float(data.i16(key + 8)) * .pi / 2048, pitch: Float(data.i16(key + 6)) * .pi / 2048,
                    roll: Float(data.i16(key + 10)) * .pi / 2048)
            }
        }
        self.characters = characters
    }

    package func shot(at time: Int) -> Shot {
        let (from, to, share) = keys(of: camera, at: time)
        return Shot(
            eye: from.eye + (to.eye - from.eye) * share, target: from.target + (to.target - from.target) * share,
            projection: from.projection + (to.projection - from.projection) * share)
    }

    /// Nil for a character that is not in the scene.
    package func place(of name: String, at time: Int) -> Place? {
        guard let track = characters[String(name.prefix(Self.nameLength))] else { return nil }

        let (from, to, share) = keys(of: track, at: time)
        return Place(
            position: from.position + (to.position - from.position) * share,
            yaw: from.yaw + (to.yaw - from.yaw).nearestTurn * share,
            pitch: from.pitch + (to.pitch - from.pitch).nearestTurn * share,
            roll: from.roll + (to.roll - from.roll).nearestTurn * share)
    }

    /// `Dms_KeyframeInterpGet`.
    private func keys<Key>(of track: Track<Key>, at time: Int) -> (from: Key, to: Key, share: Float) {
        let frame = time >> 12, share = Float(time & 4095) / 4096
        switch ends[frame] {
        case nil: return (track.key(at: frame), track.key(at: frame + 1), share)
        case true?: return (track.key(at: frame), track.key(at: frame), 0)
        case false?: return (track.key(at: frame - 1), track.key(at: frame), share + 1)
        }
    }

    private static func track<Key>(
        _ data: Data, at entry: Int, keySize: Int, read: (Int) throws -> Key
    ) throws -> Track<Key> {
        let count = data.u16(entry), holdCount = data.u8(entry + 2)
        let holds = data.u32(entry + 8), keys = data.u32(entry + 12)
        guard count > 0 else { throw FormatError("Scene track without keys.") }

        try data.check(holds, holdCount * Size.hold)
        try data.check(keys, count * keySize)
        return Track(
            keys: try (0..<count).map { try read(keys + $0 * keySize) },
            holds: try (0..<holdCount).map { index in
                let hold = holds + index * Size.hold
                let first = data.u16(hold), last = data.u16(hold + 2), key = data.u16(hold + 4)
                guard first <= last, key < count else { throw FormatError("Invalid scene hold.") }

                return Hold(frames: first...last, key: key)
            })
    }

    /// From 1/256 m with Y down and Z backwards.
    private static func point(_ data: Data, at offset: Int, origin: SIMD3<Float>) -> SIMD3<Float> {
        let point = SIMD3(Float(data.i16(offset)), Float(data.i16(offset + 2)), Float(data.i16(offset + 4)))
        return (origin + point) * SIMD3<Float>(1, -1, -1) / 256
    }
}

private extension Float {
    /// The same angle within half a turn of zero.
    var nearestTurn: Float { remainder(dividingBy: 2 * .pi) }
}
