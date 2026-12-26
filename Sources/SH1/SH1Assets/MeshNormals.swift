import Foundation
import simd

/// The authored shading normals of one LM or ILM mesh.
///
/// A record stores a direction and how many consecutive shading slots share it. The original lights the
/// direction once and writes the result to that whole run (`func_80057A3C`). Each packet corner then names
/// a slot, separately from its vertex. See `s_MeshHeader` and `s_Normal` in bodyprog/formats/model.h.
///
/// The objects of a body go through `func_8005AA08` instead, where every record has one slot, whatever its run says.
struct MeshNormals {
    /// Byte offsets in the 24-byte mesh header.
    private enum Header {
        static let recordCount = 2
        static let records = 16
    }

    /// Three signed direction bytes, then the unsigned length of the run.
    private enum Record {
        static let size = 4
        static let run = 3
    }

    /// Byte offset of the flags in the 16-byte header of an object. Bit 0, `field_B_0`, is set for a part of a body.
    private static let flags = 11

    /// Byte offset of the four slot indices in a 20-byte packet.
    static let packetSlots = 16

    /// Outward unit directions by slot, in the space of the mesh's vertices. Zero for a face that no lamp lights.
    let slots: [SIMD3<Float>]

    /// - Parameters:
    ///   - header: The mesh header's offset in `data`. The caller has checked its range.
    ///   - base: Where the file's pointers are relative to.
    ///   - isBody: Whether the object is part of a body, see ``isBody(_:object:)``.
    init(_ data: Data, header: Int, base: Int = 0, isBody: Bool) throws {
        let count = data.u8(header + Header.recordCount)
        let records = base + data.u32(header + Header.records)
        try data.check(records, count * Record.size)

        var slots = [SIMD3<Float>]()
        for index in 0..<count {
            let record = records + index * Record.size
            let stored = SIMD3(Float(data.i8(record)), Float(data.i8(record + 1)), Float(data.i8(record + 2)))
            // The disc's directions point into the surface.
            let direction = stored == .zero ? .zero : -simd_normalize(stored)
            slots.append(contentsOf: repeatElement(direction, count: isBody ? 1 : data.u8(record + Record.run)))
        }
        self.slots = slots
    }

    /// `func_80057090` picks the function by this.
    ///
    /// - Parameter object: The offset of the object's header, `s_ModelHeader`.
    static func isBody(_ data: Data, object: Int) -> Bool { data.u8(object + flags) & 1 != 0 }
}
