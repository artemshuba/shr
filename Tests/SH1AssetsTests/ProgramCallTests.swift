import SH1TestSupport
import Testing
import simd
@testable import SH1Assets

/// What functions of the main program answer to those of a map.
struct ProgramCallTests {
    private static let ground = ProgramFloor(height: 0, kind: 0)

    private static func decode(
        _ function: SharedFunction, _ arguments: [UInt32], by decoder: inout CallDecoder, in memory: inout ConsoleMemory
    ) -> CallDecoder.Reply {
        let rest = [UInt32](repeating: 0, count: MapCall.argumentCount - arguments.count)
        let call = MapCall(address: function.rawValue, arguments: arguments + rest)
        return decoder.decode(call, in: &memory) { _ in Self.ground }
    }

    /// func_80055A90 with preset 1, whose tint is 121, 128 and 138 in 1/128: near the eye, and halfway into the fog,
    /// where D_800AE1C0 has 176 of 256.
    @Test(arguments: [(0, [121, 128, 138]), (27648, [37, 40, 43])] as [(Int, [UInt8])])
    func worldLightColorsTheShards(depth: Int, color: [UInt8]) {
        var decoder = CallDecoder(skeletons: [:]) { _ in nil }, memory = ConsoleMemory()
        decoder.light = .street
        let added: UInt32 = 0x801f_0000, tint = added + 4
        _ = Self.decode(.worldColor, [added, tint, 0, UInt32(depth)], by: &decoder, in: &memory)
        #expect((0..<3).map { memory.byte(tint + $0) } == color)
    }

    /// Without fog the distance changes nothing.
    @Test func clearAirKeepsTheColor() {
        #expect(LightEnvironment.nowhere.clearness(at: 100) == 1)
        #expect(LightEnvironment.street.clearness(at: 13.5) == 1.0 / 256)
    }

    /// Vc_UpdateLookAtPointSetAlt: 5 cm above and 30 cm before the head, seen from a metre behind and 20 cm higher.
    @Test(arguments: [0, 0.7, -2.4] as [Float]) func headLeadsTheCamera(yaw: Float) throws {
        var decoder = CallDecoder(skeletons: [:]) { _ in nil }, memory = ConsoleMemory()
        let turn = simd_float3x3(simd_quatf(angle: yaw, axis: [0, 1, 0])), head = SIMD3<Float>(4, -1.6, 9)
        decoder.bones[2] = BonePlace(axes: turn, position: head)
        guard
            case .request(.lookFromBone(let place, let axes)) = Self.decode(
                .lookFromHead, [], by: &decoder, in: &memory)
        else {
            Issue.record("The camera stays where it is.")
            return
        }

        // The original has Y down and Z ahead.
        let flip = SIMD3<Float>(1, -1, -1), target = (head + turn * [0, -0.05, 0.3]) * flip
        #expect(simd_distance(place, (head + turn * [0, -0.25, -0.7]) * flip) < 0.0001)
        #expect(simd_distance(-axes.columns.2, simd_normalize(target - place)) < 0.0001)
        #expect(axes.columns.1.y > 0.9)
    }

    @Test func nobodyLeadsTheCamera() {
        var decoder = CallDecoder(skeletons: [:]) { _ in nil }, memory = ConsoleMemory()
        guard case .answer = Self.decode(.lookFromHead, [], by: &decoder, in: &memory) else {
            Issue.record("The camera follows a head that is not there.")
            return
        }
    }
}
