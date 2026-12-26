import AtomicBase
import SHCore
import SHRendering
import simd
import Testing

@MainActor
struct CharacterMeshTests {
    private let material = BasicMaterial(color: Vector3(1, 1, 1))

    /// A triangle on joint 1, and one on joint 0 for each of the hands 17 and 18.
    private let skin = CharacterSkin(
        jointCount: 2,
        parts: [
            .init(corners: triangle(joint: 1)),
            .init(variant: 17, corners: triangle(joint: 0)),
            .init(variant: 18, corners: triangle(joint: 0)),
        ])

    private static func triangle(joint: Int) -> [CharacterSkin.Corner] {
        [SIMD2<Float>(0, 0), [1, 0], [0, 1]].map { .init(joint: joint, point: SIMD3($0, 0) * 256, uv: $0) }
    }

    private func meshes(_ character: Node) -> [(node: Node, component: MeshComponent)] {
        character.children.compactMap { child in child.getComponent(MeshComponent.self).map { (child, $0) } }
    }

    @Test func oneNodeStaysAcrossCharacters() throws {
        let parent = Node(name: "Actors")
        let actor = CharacterMesh(parent: parent)
        let node = try #require(parent.children.first)
        #expect(!actor.isInstalled)

        actor.install(skin, material: material)
        #expect(actor.isInstalled && meshes(node).count == 3)
        #expect(meshes(node).allSatisfy { $0.component.castsShadows })
        actor.clear()
        #expect(!actor.isInstalled && node.children.isEmpty && actor.material == nil)

        actor.install(
            CharacterSkin(jointCount: 1, parts: [.init(corners: Self.triangle(joint: 0))]), material: material)
        #expect(actor.isInstalled && meshes(node).count == 1)
        #expect(parent.children.count == 1 && parent.children.first === node)
    }

    /// The color still leads a shader from the moved corner to its joint, and the next pose starts afresh.
    @Test func bendMovesCornersAndKeepsTheWayToTheJoint() throws {
        let parent = Node(name: "Actors"), actor = CharacterMesh(parent: parent)
        actor.install(skin, material: material, jointOrigins: true)
        let node = try #require(parent.children.first)
        var joint = simd_float4x4(diagonal: SIMD4(1.0 / 256, -1.0 / 256, -1.0 / 256, 1))
        joint.columns.3 = SIMD4(1, 2, 3, 1)

        actor.pose([joint, joint], variants: [17]) { corners in
            for index in corners.indices { corners[index] *= 0.5 }
        }
        let bent = meshes(node)[0].component.mesh.deformedVertices
        #expect(bent.map(\.position) == [Vector3(0.5, 1, 1.5), Vector3(1, 1, 1.5), Vector3(0.5, 0.5, 1.5)])
        for vertex in bent {
            let normal = SIMD3(vertex.normal.x, vertex.normal.y, vertex.normal.z), direction = vertex.tangent.direction
            let side = SIMD3(direction.x, direction.y, direction.z)
            let way = normal * vertex.color.x + side * vertex.color.y + simd_cross(normal, side) * vertex.color.z
            let origin = SIMD3(vertex.position.x, vertex.position.y, vertex.position.z) - way / 256
            #expect(simd_distance(origin, [1, 2, 3]) < 0.01)
        }

        actor.pose([joint, joint], variants: [17])
        #expect(meshes(node)[0].component.mesh.deformedVertices[0].position == Vector3(1, 2, 3))
    }

    @Test func jointsMoveTheirCornersAndOnlyTheChosenHandShows() throws {
        let parent = Node(name: "Actors")
        let actor = CharacterMesh(parent: parent)
        actor.install(skin, material: material)
        let node = try #require(parent.children.first)

        let toMetres = simd_float4x4(diagonal: SIMD4(1.0 / 256, -1.0 / 256, -1.0 / 256, 1))
        var raised = toMetres
        raised.columns.3 = SIMD4(0, 2, 0, 1)
        actor.pose([toMetres, raised], variants: [18])
        #expect(meshes(node).map(\.node.isVisible) == [true, false, true])
        let body = meshes(node)[0].component.mesh, hand = meshes(node)[2].component.mesh
        #expect(body.deformedVertices.map(\.position) == [Vector3(0, 2, 0), Vector3(1, 2, 0), Vector3(0, 1, 0)])
        #expect(hand.deformedVertices.map(\.position) == [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, -1, 0)])
        #expect(body.vertices.map(\.uv) == [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)])

        // The mesh is deformed, not replaced: its rest vertices stay, and so does its identity.
        actor.pose([raised, toMetres], variants: [17])
        let moved = meshes(node)[0].component.mesh
        #expect(moved.id == body.id && moved.vertices[1].position == body.vertices[1].position)
        #expect(moved.deformation != nil)
    }

    @Test func yawTurnsFromForwardTowardsNegativeX() throws {
        let parent = Node(name: "Actors")
        let actor = CharacterMesh(parent: parent)
        actor.place(at: [3, 1, -2], yaw: .pi / 2)
        let node = try #require(parent.children.first)
        let ahead = Node(name: "Ahead")
        ahead.position = Vector3(0, 0, 1)
        node.addChild(ahead)
        #expect((ahead.worldPosition - Vector3(2, 1, -2)).length() < 1e-5)
    }

    @Test func jointsTurnTheirNormals() throws {
        let corners = [SIMD2<Float>(0, 0), [1, 0], [0, 1]].map {
            CharacterSkin.Corner(joint: 0, point: SIMD3($0, 0), normal: [0, 0, 1], uv: $0)
        }
        let parent = Node(name: "Actors")
        let actor = CharacterMesh(parent: parent)
        actor.install(CharacterSkin(jointCount: 1, parts: [.init(corners: corners)]), material: material)

        // A quarter turn about Y takes +Z to +X. The scale must not reach the direction.
        let scale = simd_float4x4(diagonal: SIMD4(1.0 / 256, 1.0 / 256, 1.0 / 256, 1))
        actor.pose([simd_float4x4(simd_quatf(angle: .pi / 2, axis: [0, 1, 0])) * scale])
        let node = try #require(parent.children.first)
        for vertex in meshes(node)[0].component.mesh.deformedVertices {
            let normal = SIMD3(vertex.normal.x, vertex.normal.y, vertex.normal.z)
            #expect(simd_distance(normal, [1, 0, 0]) < 1e-5)
        }
    }
}
