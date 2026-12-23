import SH1Assets

/// sharedFunc_800D3300_5_s00 runs after animation. A negative timer
/// delays the hurt cue. Attack and hurt requests expire on this tick,
/// even if a previous sound still owns the timer.
struct ScratcherVoice: Sendable {
    private(set) var delay = 0, callDelay = 0
    private(set) var first = 0, second = 0

    mutating func update(delta: Int, control: Int, clock: ScratcherPlayback, speed: Int,
                         distance: Int, airborne: Bool, struck: Bool, hurt: Bool,
                         random: inout CombatRandom, play: (CombatCue, Int, Int?) -> Void) {
        let canCall = delay == 0
        if delay > 0 {
            delay = max(0,delay - delta)
        } else if delay < 0 {
            delay += delta
            if delay >= 0 {
                delay = 3072
                play(.clawHurt,128,nil)
            }
        } else if struck {
            play(airborne ? .clawOverhead : .clawGround,128,nil)
            delay = 2048
        } else if hurt {
            delay = -1228
        }

        let waiting = control == 1 || control == 16
        if canCall && (waiting || (2...3).contains(control) || (5...7).contains(control)) {
            if callDelay > 0 {
                callDelay = max(0, callDelay - delta)
            } else if random.rand16(.voice) & (waiting ? 511 : 255) == 0 &&
                        distance > (waiting ? 26624 : 18432) {
                callDelay = 14336 + random.rand16(.voice) % (waiting ? 18432 : 16384)
                play(.clawCall,128,nil)
            }
        }

        let frame = clock.frame
        if clock.active && (clock.motion == .run || clock.motion == .walk) {
            let run = clock.motion == .run
            let a = run ? (frame == 276 || frame == 267) : (277...278).contains(frame)
            let b = run ? (272...273).contains(frame) : (285...286).contains(frame)
            if (b && second == 0) || (a && first == 0) {
                let base = run ? 88 : 120
                let speedPitch = ((speed << 12) / (run ? 12288 : 11468)) >> 5
                let pitch = base + speedPitch + (random.rand16(.pitch) & 15)
                play(.clawStep, run ? 32 : 128, pitch)
            }
            first = a ? 1 : 0
            second = b ? 1 : 0
        } else if clock.active && clock.motion == .wall {
            let start = (second+1)*11
            if second < 3 && (start...start+1).contains(frame) {
                play(.clawStep,128,-16)
                second += 1
            }
        } else {
            first = 0
            second = 0
        }
    }
}
