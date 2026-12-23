import AtomicAnimation
import AtomicAnimationCore
import AtomicBase
import Foundation
import SHCore
import simd

/// A character on screen. The game computes the joints, and Atomic's skinning moves the vertices.
@MainActor
public final class CharacterMesh {
    private struct Part {
        let variant: Int?
        let node: Node
        let component: MeshComponent
    }

    /// Whether there is a character to draw.
    public var isInstalled: Bool { animator != nil }
    public var material: (any Material)? {
        didSet { parts.forEach { $0.component.material = material } }
    }

    public var castsShadows = true {
        didSet { parts.forEach { $0.component.castsShadows = castsShadows } }
    }

    private let node = Node(name: "Character")
    private var animator: AnimatorComponent?
    private var parts: [Part] = []

    public init(parent: Node) {
        parent.addChild(node)
    }

    public func clear() {
        parts.forEach { $0.node.removeFromParent() }
        parts.removeAll()
        if let animator { node.removeComponent(animator) }
        animator = nil
        material = nil
    }

    /// Replaces the character. It shows nothing sensible until its first ``pose(_:variants:)``.
    public func install(_ skin: CharacterSkin, material: any Material) {
        clear()
        do {
            let animator = AnimatorComponent(skeleton: try Self.skeleton(of: skin))
            node.addComponent(animator)
            for (index, part) in skin.parts.enumerated() {
                let child = try animator.addSkinnedMesh(
                    Self.geometry(of: part, jointCount: skin.jointCount), template: Self.template(for: part),
                    material: material, name: "Part \(index)")
                guard let component = child.getComponent(MeshComponent.self) else { continue }
                component.castsShadows = castsShadows
                parts.append(Part(variant: part.variant, node: child, component: component))
            }
            self.animator = animator
            self.material = material
        } catch {
            preconditionFailure("CharacterSkin checks its joints: \(error)")
        }
    }

    /// Moves the joints: each matrix takes its joint's space to the character's, in metres with Y up.
    ///
    /// - Parameter variants: The interchangeable parts to show.
    public func pose(_ joints: [simd_float4x4], variants: Set<Int> = []) {
        animator?.setModelTransforms(joints)
        for part in parts {
            part.node.isVisible = part.variant.map(variants.contains) ?? true
        }
    }

    /// Puts the character's origin at `position`, turned by `yaw` from +Z towards −X.
    public func place(at position: SIMD3<Float>, yaw: Float = 0) {
        node.position = Vector3(position.x, position.y, position.z)
        node.orientation = Quaternion(axis: Vector3(0, 1, 0), angle: -yaw)
    }

    /// The joints without a hierarchy: the game composes them itself.
    private static func skeleton(of skin: CharacterSkin) throws -> Skeleton {
        try Skeleton(
            joints: (0..<skin.jointCount).map {
                Skeleton.Joint(name: jointName($0), parent: nil, bindTransform: .identity)
            })
    }

    private static func geometry(of part: CharacterSkin.Part, jointCount: Int) throws -> SkinnedGeometry {
        let influences = part.corners.enumerated().map { index, corner in
            SkinBinding.Influence(vertex: index, joint: corner.joint, weight: 1)
        }
        // The points are already in their joints' spaces, so nothing has to be undone first.
        let skin = try Skin(
            jointNames: (0..<jointCount).map(jointName),
            inverseBindMatrices: Array(repeating: matrix_identity_float4x4, count: jointCount),
            binding: SkinBinding(vertexCount: part.corners.count, influences: influences))
        return SkinnedGeometry(
            positions: part.corners.map(\.point), normals: part.corners.map(\.normal), skin: skin)
    }

    /// The second texture coordinate names the joint of each vertex, for shaders that light a body bone by bone.
    private static func template(for part: CharacterSkin.Part) -> Mesh {
        Mesh(
            vertices: part.corners.map {
                Vertex(position: .zero, color: Vector3(1, 1, 1), uv: Vector2($0.uv.x, $0.uv.y),
                    uv1: Vector2(Float($0.joint), 0))
            })
    }

    private static func jointName(_ index: Int) -> String { "joint\(index)" }
}
