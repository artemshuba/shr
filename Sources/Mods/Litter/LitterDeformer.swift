import AtomicBase
import Foundation
import Metal
import simd

/// Draws pieces of litter where they are now. The graphics chip moves the vertices, so a piece costs two vectors a
/// frame.
enum LitterDeformer {
    /// How much light from above a piece lets through when it stands upright.
    private static let glow: Float = 2
    /// The first vector while there is no camera yet: high above the street.
    static let above = SIMD4<Float>(0, 1e4, 0, 1)

    private static let kernel = MeshDeformationKernel(identifier: "shr.litter", functionName: "litter_place") {
        device in
        let source = """
            #include <metal_stdlib>
            using namespace metal;
            \(MeshDeformationKernel.vertexDeclaration)
            constant float litter_glow = \(glow);
            """
        return try device.makeLibrary(source: source + "\n" + ModShader.source("Litter"), options: nil)
    }

    /// - Parameter shapes: The vertices of each piece around its center.
    static func make(_ shapes: [[Vertex]]) -> MeshDeformer {
        let owners = shapes.enumerated().flatMap { index, shape in shape.map { _ in UInt32(index) } }
        return MeshDeformer(
            restVertices: shapes.flatMap(\.self), kernel: kernel, constants: [owners.withUnsafeBytes { Data($0) }]
        ) { rest, places in
            rest.indices.map { index in
                let piece = Int(owners[index])
                return place(index, of: rest, at: places[1 + piece * 2], turn: places[2 + piece * 2], eye: places[0])
            }
        }
    }

    /// The two vectors of a piece.
    /// - Parameter center: In rendered coordinates. `nil` draws nothing.
    static func parameters(center: SIMD3<Float>?, turn: simd_quatf) -> (SIMD4<Float>, SIMD4<Float>) {
        (center.map { SIMD4($0, 1) } ?? .zero, turn.vector)
    }

    /// The same as `litter_place` in Litter.metal.
    private static func place(
        _ index: Int, of rest: [Vertex], at place: SIMD4<Float>, turn: SIMD4<Float>, eye: SIMD4<Float>
    ) -> Vertex {
        let center = SIMD3(place.x, place.y, place.z), eye = SIMD3(eye.x, eye.y, eye.z)
        let turn = simd_quatf(vector: turn)
        let corner = index % 3, first = index - corner
        let a = vector(rest[first].position), b = vector(rest[first + 1].position)
        let c = vector(rest[first + 2].position)

        let face = turn.act(simd_cross(b - a, c - a))
        let isBack = simd_dot(face, eye - center - turn.act(a)) < 0
        var vertex = rest[isBack && corner > 0 ? first + 3 - corner : index]
        let side = turn.act(vector(vertex.normal)) * (isBack ? -1 : 1)

        var normal = side + [0, glow * (1 - abs(turn.act([0, 1, 0]).y)), 0]
        normal -= min(simd_dot(normal, side), 0) * side
        normal = simd_length_squared(normal) > 1e-6 ? simd_normalize(normal) : side
        let position = center + turn.act(vector(vertex.position) * place.w)
        vertex.position = Vector3(position.x, position.y, position.z)
        vertex.normal = Vector3(normal.x, normal.y, normal.z)
        return vertex
    }

    private static func vector(_ v: Vector3) -> SIMD3<Float> { [v.x, v.y, v.z] }
}
