import SHCore
import Testing
@testable import SH1Game

/// Vw_AabbVisibleInScreenCheck and Vw_WorldScreenMatrixAtPositionGet, EUR
/// view/vw_calc.c 428–529 at ae9ba34, compiled for the host with the box of
/// Stalker_Control_3. The screen is 320 by 255 with a projection of 240. The
/// GTE is replaced by its documented transform with an exact division, the
/// camera matrix is built from rounded sines and GsIDMATRIX2, which stretches the
/// world by 17/16 before the camera turns to it. 1,200 views from up to 5 m above
/// and 28 m away, some of them behind the camera. V is visible, H hidden. A
/// question mark is within 3 pixels of the edge, or has a corner within a unit of the
/// closest depth, where rounding may decide.
@Test func combatScreenBox() {
    let expected = """
        HHHHVVVVVVHVHVVVHVH?HVHHVVHHVHHVVVHHHHVHHVHHHHVHHHHHHHHHVHHVVVVHHHVHVVVVVHVVHVVHHVHVVVVHHHVHVHHHHHVH
        VVVV?VVHVHHVHHVHHHHHVVVVHVVVHHHVHHHHVVVVVVHHVHHVVVHHHVVHVHV?HVHHVHVHHVHVHVVH?HHHHHHHVHHHHHHHVHHHVVVV
        VVVHHVVVHVHVVVH?VVHHHVHVHVVVHVHVVVVHHHVHVVHVHHHHVHHVHHHVHHVHHVHVHVVVHVHHHVHHVHHVVHVHHHVVHHVHHHVHVHHH
        VVHHHHVHHHVHHVVHHVVVHHHVHHHHHHVVVVHVVHVVHHVHHVHHVHVHHVHVHHHHHHVHHHVVHVVHVVVVVHVHVVHHHHHHHHVHHVHHVVVV
        HHHHHHHHVVHVHVVHHVHHVHHHHVHVHHHHHHVHHVVHHVVVHVHVHVHHVHVV?HHHVHHHHHVHVHHHHHHVHVH?HHHHVHVHVVVHVH?VHHVH
        VHVHVVVHVVHHVVVHVVVVHHVVVHHHHHHHVVHHHVVVVHHVHHVHHVVVVVVHVHHVHVHVHHHHHV?HHHHHVVHVVHVVVVVVH?VHHHHHVHHV
        ?VHVHVHHHHVVHHHHVHHHVHHHHHHVHHHVHVHH?HVV?HHHVVVHHVHVVHHVVVHVHHVVHHVHVVHHHVHHVHVVHHVHVHHHHHHVHVVVHHVH
        HVHHHHVVVHVHVHHVVHHHHHVVHVHVVHHVHHVHHHHHVHVH?VVHVVHHVVHH?HVHVHVHVVVHVHVVHHHHVVVHVVHHVH?HHHHVHHHVVVHH
        HHHVVVVHHVVHVVHVHHVVHVVVVVHHVHHHHVHVHVHVHHHHHVVHHHVHVHHVVHVVVVHVHVHVHHHVHHVHVVHHVHHHVHH?VHHHHHHHV?VH
        HVHHHVHVVVHHHVVVHHHHVVVHVHHHVHVHHVHHHVVVHVHVVHVHHVHVVVVHVVHHVHHHVHHVHHVHHVHVVHHVHVHHVVHHHHVHHHHHHV?H
        HHHHVHHHHHVHHHHHVHVHHVHHVHHVVHHHHHVHHHHVHVVVHHHHHVVVHVHVVHVHVVVHVHVVHHHVHHHHVHHHVHHHHVVHHHHHHVHH?HHH
        VH?VVHVHHVHHVVHHVHVHHVHHVVHVVVHHVHHHVHHHHHVHHVVVHHVHVVHHHVVHVHVHHHVVVVVHVHVHVHHHHHVHHHVHHVVH?VHVHHVH
        """
    var seed: UInt32 = 77
    func draw(_ n: Int) -> Int {
        seed = seed &* 1664525 &+ 1013904223
        return Int(seed >> 12) % n
    }

    for (i, wanted) in expected.filter({ $0 != "\n" }).enumerated() {
        let eye = SIMD3(draw(40000) - 20000, -draw(20000), draw(40000) - 20000)
        let yaw = draw(4096), pitch = draw(900) - 300
        let range = draw(5) != 0 ? 4096 + draw(24 * 4096) : draw(4096)
        let way = yaw + (draw(6) != 0 ? draw(1400) - 700 : draw(4096))
        let y = draw(4096) - 2048
        let p = SIMD3(
            eye.x + (range * CombatAngles.sine(way)) >> 12, y, eye.z + (range * CombatAngles.sine(way + 1024)) >> 12)
        guard wanted != "?" else { continue }

        let camera = CameraPose(
            position: CombatSpace.world(eye), yaw: Float(yaw) * .pi / 2048, pitch: Float(pitch) * .pi / 2048)
        let box = ScreenBox(p &+ [-4096, -7372, -4096], p &+ [4096, 0, -4096])
        #expect(box.isVisible(from: camera) == (wanted == "V"), "View \(i)")
    }
}
