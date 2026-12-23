/// The key where a prompt change of gait joins the other clip, in the same phase of the stride.
///
/// The original changes over only at two keys of each clip, player_control.c Player_LowerBodyUpdate.
/// This mapping lines up the footfalls instead: walk 6 and 18 with run 31 and 41.
enum GaitLink {
    private static let walk = PlayerLocomotion.Motion.walk.track.keys
    private static let run = PlayerLocomotion.Motion.run.track.keys
    /// The keys between the first footfall and the second one.
    static let walkStride = 6..<18
    static let runStride = 31..<41

    static func runKey(fromWalk key: Int) -> Int {
        if walkStride.contains(key) {
            return runStride.lowerBound + (key - walkStride.lowerBound) * runStride.count / walkStride.count
        }

        let phase = (key - walkStride.upperBound + walk.count) % walk.count
        let rest = (walk: walk.count - walkStride.count, run: run.count - runStride.count)
        return wrap(runStride.upperBound + phase * rest.run / rest.walk, into: run)
    }

    static func walkKey(fromRun key: Int) -> Int {
        if runStride.contains(key) {
            return walkStride.lowerBound + (key - runStride.lowerBound) * walkStride.count / runStride.count
        }

        let phase = (key - runStride.upperBound + run.count) % run.count
        let rest = (walk: walk.count - walkStride.count, run: run.count - runStride.count)
        // Round up, so that a step that has sounded is not heard again.
        return wrap(walkStride.upperBound + (phase * rest.walk + rest.run - 1) / rest.run, into: walk)
    }

    private static func wrap(_ key: Int, into keys: ClosedRange<Int>) -> Int {
        key > keys.upperBound ? key - keys.count : key
    }
}
