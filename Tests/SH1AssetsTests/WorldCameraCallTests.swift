import SH1TestSupport
import Testing
@testable import SH1Assets

/// Which maps have functions of their world that steer the camera.
@Suite(.needsDisc)
struct WorldCameraCallTests {
    private typealias Header = ConsoleLayout.Header

    private static let commands: Set<UInt32> = Set(
        [SharedFunction.cameraEye, .cameraTarget, .releaseCamera, .lookFromBone].map(\.rawValue))

    /// Map_WorldObjectsUpdate and func_44, which run once for each picture.
    @Test func sevenMapsSteerTheCamera() throws {
        let maps = try maps(calling: [Header.updateObjects, Header.updateShapes])
        #expect(
            maps == [
                // The way after Cheryl and the café, whose stories SHR tells itself.
                MapName(0, 0), MapName(0, 1),
                // The locker room and the altar.
                MapName(1, 3), MapName(2, 1),
                // The staircase of the lighthouse.
                MapName(6, 2),
                // The fights whose camera SHR moves itself.
                MapName(6, 4), MapName(7, 3),
            ])
    }

    /// The function that places the enemies.
    @Test func oneMapSteersItAsHarryArrives() throws {
        #expect(try maps(calling: [Header.initObjects, Header.spawnEvent]) == [MapName(1, 6)])
    }

    private func maps(calling headers: [Int]) throws -> [MapName] {
        let library = try TestDisc.library()
        return try Location.all.map(\.name).filter { map in
            let code = try MapCode(
                overlay: library.file(map.file), program: library.program, executable: library.executable, map: map)
            return headers.contains { header in
                let function = code.memory.word(Header.address(header))
                guard code.range.contains(function) else { return false }

                return !MapProgram.calls(of: function, in: code).isDisjoint(with: Self.commands)
            }
        }
    }
}
