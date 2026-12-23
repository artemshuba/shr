/// The animation pairs of puppet_nurse.c. No code starts pair 16, which holds the end of a slash.
package enum PuppetMotion: Int, CaseIterable, Sendable {
    case slash = 1
    case stagger
    /// Control 3, a fall that ends in ``lie``.
    case fall
    /// Control 4, a fall to the knees that goes on with ``sink``.
    case kneel
    /// From the knees to the ground. A body with health left repeats it.
    case sink
    case grab
    /// Two fits that interrupt its walk.
    case twitch, shudder
    case run
    /// It steps back from Harry.
    case retreat
    case step, stepLong, stepUneven
    /// The body after ``fall`` and after ``sink``.
    case lie, lieSunk
    /// It stands still after a step and after everything else.
    case pause = 17, stand
    /// The keys of ``twitch`` at a tenth of its rate, before it knows of Harry.
    case sway
    /// ``run`` once, after ``stand``.
    case startRun
    /// The keys of ``slash``, slower, while Harry cannot be hurt.
    case slashSlowly
    /// The end of ``fall`` again, when a lying body takes the last hit.
    case jolt
}
