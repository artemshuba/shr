import SH1Assets
@testable import SH1Game

extension World {
    /// The flag of the scene that greets Harry in front of the café.
    private static let hasLeftCafe = 146

    /// The old town once Harry can walk there.
    static func town(_ map: MapScene) -> World {
        var world = World(map: map)
        world.play(map.story?.playableRows ?? [], flags: [hasLeftCafe])
        return world
    }

    /// Only these rows are left of the map, and none of them has started.
    mutating func play(_ rows: [MapEvent], flags: Set<Int>) {
        events = EventDispatcher(rows, flags: flags)
        script = nil
    }
}
