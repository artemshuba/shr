import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The angles and roots of the original's math library.
struct CombatAnglesTests {
    /// Every quotient that `ratan2` can look up, in each quarter of the turn.
    @Test(.needsDisc) func anglesAreThoseOfTheDisc() throws {
        let table = try TestDisc.combatAssets().angle
        for part in 0...1024 {
            for (x, z) in [(part, 1024), (1024, part), (-part, 1024), (part, -1024), (-1024, -part)] {
                #expect(CombatAngles.angle(x, z) == table(x, z))
            }
        }
    }

    /// Every mantissa of the table, and numbers from all of its sizes.
    @Test(.needsDisc) func rootsAreThoseOfTheDisc() throws {
        let table = try RootTable(TestDisc.library())
        for mantissa in 64...255 {
            #expect(CombatRoot.whole(mantissa << 18) == table(mantissa << 6))
            for shift in stride(from: 0, through: 22, by: 2) {
                #expect(CombatRoot.q12(mantissa << shift) == table(mantissa << shift))
            }
        }
    }

    /// The table knows only the first eight bits of a number.
    @Test func rootsAreCutShort() {
        #expect(CombatRoot.whole(64 * 64) == 64 && CombatRoot.whole(65 * 65) == 64 && CombatRoot.whole(66 * 66) == 65)
        #expect(CombatRoot.whole(0) == 0 && CombatRoot.whole(1) == 1 && CombatRoot.q12(4096) == 4096)
    }

    /// An enemy on the other side of a map is farther away than the registers of the original can square.
    @Test func farDistancesDoNotOverflow() {
        #expect((3_990_000...4_000_000).contains(CombatRoot.length([4_000_000, 0])))
        #expect((4_950_000...5_000_000).contains(CombatRoot.length([3_000_000, -4_000_000])))
        #expect((4_950_000...5_000_000).contains(CombatRoot.whole(25_000_000_000_000)))
        #expect(CombatRoot.length([300, 400]) == 499)
    }
}
