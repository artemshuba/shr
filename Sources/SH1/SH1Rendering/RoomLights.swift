import AtomicBase
import simd

/// The sky and the unseen walls of a ``RoomLighting`` in the scene. The light of its panels is in ``RoomProbes``.
@MainActor
final class RoomLights {
    private let node = Node(name: "Room lights")

    /// - Parameter origin: The renderer's origin on the map.
    init(_ lighting: RoomLighting, parent: Node, origin: SIMD3<Float>) {
        let sky = lighting.sky, sun = Node(name: "Sky")
        sun.addComponent(
            LightComponent(
                type: .directional, color: Vector3(sky.color.x, sky.color.y, sky.color.z), castsShadows: true))
        sun.lookAt(target: Vector3(-sky.toward.x, -sky.toward.y, -sky.toward.z))
        node.addChild(sun)

        for wall in lighting.walls {
            let place = (wall.low + wall.high) / 2 - origin, size = wall.high - wall.low
            let part = MeshComponent(mesh: Primitives.cube())
            part.isShadowOnly = true
            let box = Node(name: "Wall")
            box.addComponent(part)
            box.position = Vector3(place.x, place.y, place.z)
            box.scale = Vector3(size.x, size.y, size.z)
            node.addChild(box)
        }
        parent.addChild(node)
    }

    func remove() { node.removeFromParent() }
}
