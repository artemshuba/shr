import SH1Assets
import SHCore

/// What a waiting Hanged Scratcher needs to notice Harry: HangedScratcher_Control_1 and HangedScratcher_Control_5.
struct ScratcherSenses {
    var light = EnemyLight.day
    /// Nil if nobody looks.
    var camera: CameraPose?

    /// Under the ceiling and on the floor. By day it sees nothing.
    func sight(isOverhead: Bool) -> EnemySight? {
        switch light {
        case .day: nil
        case .lamp:
            isOverhead
                ? EnemySight(base: 8192, reach: 6144, power: 2) : EnemySight(base: 6144, reach: 2048, power: 2)
        case .dark:
            isOverhead
                ? EnemySight(base: 6144, reach: 1228, power: 2) : EnemySight(base: 4915, reach: 1228, power: 2)
        }
    }
}
