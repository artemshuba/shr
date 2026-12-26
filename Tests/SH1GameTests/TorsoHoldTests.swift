import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

// The paths of LegHoldTests through player_control.c states 10, 13, 16 and 20, compiled the same way with PAL
// MAP3_S03 rows 0–9 and attack 56. The puppet stands farther away in two paths and in the grid, on both sides of
// the 1 m where Harry comes free.
@Test func combatTorsoHold() throws {
    let expected: [Int: [HoldReplay.Result]] = [
        25: [
            (77, 0xd0adbfa5), (89, 0xc02e5e2d), (47, 0x31d4d000), (58, 0xaf7f1821), (82, 0x73804624),
            (75, 0x8b044133), (97, 0x7813fd3e), (188, 0x90d7e2de), (45, 0x1cd4f831), (73, 0x72b423a3),
            (87, 0x4968df40), (76, 0x64a56637), (38, 0x4077aa6b), (97, 0x58ddfbbc), (42, 0xb13125fc),
            (6, 0x076c5e21), (97, 0x2d016d9a), (107, 0x971a514c), (47, 0x0effdd84), (56, 0x730c75c0),
            (42, 0xf60ba5d5), (42, 0x5e20d346), (30, 0x37153f5e),
        ],
        120: [
            (362, 0x4af45498), (421, 0xc0fa99ea), (219, 0x71d43b23), (271, 0x36c453d9), (386, 0x58605662),
            (354, 0xfb512487), (459, 0xef947c1a), (903, 0x20566252), (216, 0xc99b405e), (351, 0xa0170a6a),
            (411, 0x51dd6f18), (359, 0xa8dcc8c8), (171, 0x16148064), (459, 0xcdf7abf8), (195, 0x4440f6fc),
            (29, 0xb15036a2), (459, 0x70395d30), (506, 0x4e73b467), (219, 0xdd3f9881), (263, 0x52b4ae66),
            (195, 0x51bac4e9), (195, 0x693ad55a), (144, 0x04d43d78),
        ],
    ]
    for hz in [25, 120] {
        let rows = try #require(expected[hz])
        #expect(rows.count == HoldReplay.cases.count)
        for (i, path) in HoldReplay.cases.enumerated() {
            var q = path
            q.hold = .torso
            if q.gap > 3000 { q.gap += 849 }
            let result = q.run(hz: hz)
            #expect(result == rows[i], "Hold \(i) at \(hz) Hz")
        }
    }
}

@Test(arguments: [(25, (51685, 0xb60e6190)), (120, (245601, 0x4511831a))])
func combatTorsoHoldGrid(hz: Int, expected: (updates: Int, check: UInt32)) {
    var updates = 0
    var check: UInt32 = 0
    for i in 0..<HoldReplay.gridSize {
        let result = HoldReplay.grid(i, hold: .torso).run(hz: hz)
        updates += result.ticks
        check = check &* 31 &+ result.check
    }
    #expect(updates == expected.updates && check == expected.check, "\(updates) \(String(check, radix: 16))")
}
