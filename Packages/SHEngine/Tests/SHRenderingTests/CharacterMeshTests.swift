import AtomicBase
import SHRendering
import Testing

@Test @MainActor func characterUsesOneMeshAcrossVisibilityChanges() throws {
    let parent = Node(name: "Actors")
    let actor = CharacterMesh(parent: parent)
    #expect(!actor.isVisible)
    actor.install(uvs: [[0, 0], [1, 0], [0, 1]])
    #expect(actor.isVisible && parent.children.count == 1)
    let mesh = try #require(parent.children.first?.getComponent(MeshComponent.self))
    #expect(mesh.castsShadows)
    actor.clear()
    #expect(!actor.isVisible && mesh.mesh.vertices.isEmpty)
    actor.install(uvs: [[0, 0], [1, 0], [0, 1]])
    #expect(actor.isVisible && parent.children.count == 1)
    #expect(mesh.mesh.vertices.count == 3)
}
