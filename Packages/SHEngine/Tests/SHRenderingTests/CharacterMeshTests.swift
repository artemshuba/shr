import AtomicBase
import SHRendering
import Testing

@Test @MainActor func replacingACharacterMovesItsShadowBetweenScenes() {
    let parent = Node(name: "Actors")
    let first = Node(name: "First scene")
    let second = Node(name: "Second scene")
    let actor = CharacterMesh(parent: parent)
    let uvs: [SIMD2<Float>] = [[0, 0], [1, 0], [0, 1]]
    #expect(!actor.isVisible)
    actor.install(uvs: uvs, shadowParent: first)
    #expect(actor.isVisible && first.children.count == 1)
    actor.install(uvs: uvs, shadowParent: second)
    #expect(first.children.isEmpty && second.children.count == 1)
    actor.clear()
    #expect(!actor.isVisible && second.children.isEmpty)
    #expect(parent.children.count == 1)
}
