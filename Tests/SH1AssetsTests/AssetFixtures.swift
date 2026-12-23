import Foundation

/// A small independent encoder for fixed-width fields in the synthetic PS1 files.
struct AssetBytes {
    private(set) var data: Data

    init(count: Int) { data = Data(count: count) }

    mutating func write<T: FixedWidthInteger>(_ value: T, at offset: Int) {
        withUnsafeBytes(of: value.littleEndian) { field in
            data.replaceSubrange(offset..<(offset + field.count), with: field)
        }
    }

    mutating func append(_ bytes: [Int8]) {
        data.append(contentsOf: bytes.map(UInt8.init(bitPattern:)))
    }
}

/// One root translation per frame followed by signed Q7 matrices, in row order.
struct MotionFixture {
    struct Joint {
        var parent: Int8 = -1
        var rotation: Int8 = -1
        var translation: Int8 = -1
        var bindX: Int8 = 0
    }

    enum Rotation {
        case identity
        case quarterTurn(negativeSine: Int8)

        var rows: [Int8] {
            switch self {
            case .identity: [127, 0, 0, 0, 127, 0, 0, 0, 127]
            case .quarterTurn(let value): [0, value, 0, 127, 0, 0, 0, 0, 127]
            }
        }
    }

    struct Frame {
        var x: Int8 = 0
        var y: Int8 = 0
        let rotations: [Rotation]
    }

    let joints: [Joint]
    let frames: [Frame]
    var scaleShift: UInt8 = 0

    func encode() -> Data {
        let headerSize = 20
        let frameStart = headerSize + joints.count * 6
        let rotationCount = frames.first?.rotations.count ?? 0
        let stride = 3 + rotationCount * 9
        var bytes = AssetBytes(count: headerSize)
        bytes.write(UInt16(frameStart), at: 0)
        bytes.write(UInt8(rotationCount), at: 2)
        bytes.write(UInt8(1), at: 3)  // Translation count
        bytes.write(UInt16(stride), at: 4)
        bytes.write(UInt16(joints.count), at: 6)
        bytes.write(UInt32(frameStart + stride * frames.count), at: 12)
        bytes.write(UInt16(frames.count), at: 16)
        bytes.write(scaleShift, at: 18)
        for joint in joints {
            bytes.append([joint.parent, joint.rotation, joint.translation, joint.bindX, 0, 0])
        }
        for frame in frames {
            precondition(frame.rotations.count == rotationCount)
            bytes.append([frame.x, frame.y, 0])
            for rotation in frame.rotations { bytes.append(rotation.rows) }
        }
        return bytes.data
    }
}

/// An IPD sector at (-1, 6) with a single external model and one transform.
struct MapChunkFixture {
    var modelIndex: UInt32 = 0
    var bufferOffset: UInt32 = 100

    func encode() -> Data {
        let names = 84
        let buffer = 100
        let instance = 124
        let modelBank = 160
        var bytes = AssetBytes(count: modelBank + 20)
        bytes.write(UInt16(20), at: 0)  // IPD version
        bytes.write(Int8(-1), at: 2)
        bytes.write(Int8(6), at: 3)
        bytes.write(UInt32(modelBank), at: 4)
        bytes.write(UInt8(1), at: 8)  // Model count
        bytes.write(UInt8(1), at: 9)  // Buffer count
        bytes.write(UInt32(names), at: 20)
        bytes.write(bufferOffset, at: 24)
        bytes.write(UInt8(1), at: names)  // External model
        bytes.write(UInt8(ascii: "A"), at: names + 4)
        bytes.write(UInt8(1), at: buffer)  // Instance count
        bytes.write(UInt32(instance), at: buffer + 12)
        bytes.write(modelIndex, at: instance)

        // Q12 quarter turn about Y followed by a Q8 translation of (-1, 0, 3) metres.
        let rotation: [Int16] = [0, 0, 4096, 0, 4096, 0, -4096, 0, 0]
        for (i, element) in rotation.enumerated() {
            bytes.write(element, at: instance + 4 + 2 * i)
        }
        bytes.write(Int32(-256), at: instance + 24)
        bytes.write(Int32(768), at: instance + 32)
        bytes.write(UInt16(0x630), at: modelBank)  // LM signature
        return bytes.data
    }
}
