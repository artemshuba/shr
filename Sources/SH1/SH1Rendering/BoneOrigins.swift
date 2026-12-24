import AtomicBase
import simd

/// The PS1 lights a body once per bone, so `opening_vertex` needs the bones' origins. Actors leave the vectors of
/// ``SurfaceDetail`` from 5 to 11 free. Two coordinates share one number there.
enum BoneOrigins {
    static let limit = 18

    /// Coordinates from −4 to 4 m in steps of 2 mm.
    private static let reach: Float = 4
    private static let stepsPerMetre: Float = 512
    private static let steps: Float = 4096

    /// Where the body has to stand for its bones to fit. An enemy's joints are places in the world, so its first bone
    /// takes the part of the origin.
    static func anchor(of joints: [simd_float4x4]) -> SIMD3<Float> {
        guard let root = joints.first?.columns.3 else { return .zero }

        let origin = SIMD3(root.x, root.y, root.z)
        return simd_reduce_max(abs(origin)) < reach / 2 ? .zero : origin
    }

    @MainActor static func apply(_ joints: [simd_float4x4], to material: ShaderMaterial) {
        let numbers = packed(joints.prefix(limit).map { SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) })
        material.parameters.vector5 = numbers[0]
        material.parameters.vector6 = numbers[1]
        material.parameters.vector7 = numbers[2]
        material.parameters.vector8 = numbers[3]
        material.parameters.vector9 = numbers[4]
        material.parameters.vector10 = numbers[5]
        material.parameters.vector11 = numbers[6]
    }

    static func packed(_ origins: [SIMD3<Float>]) -> [SIMD4<Float>] {
        var vectors = [SIMD4<Float>](repeating: .zero, count: 7)
        for (index, value) in origins.flatMap({ [$0.x, $0.y, $0.z] }).enumerated() {
            let step = simd_clamp(((value + reach) * stepsPerMetre).rounded(), 0, steps - 1)
            vectors[index / 8][index / 2 % 4] += index % 2 == 0 ? step : step * steps
        }
        return vectors
    }
}
