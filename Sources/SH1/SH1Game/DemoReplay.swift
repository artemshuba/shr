import SHCore
import SH1Assets

/// One-based PLAY record numbers, including when replaying an excerpt.
/// Only advance on eligible game updates. The host owns loading and fades.
struct DemoReplay {
    // MainLoop always budgets demo input at 60 ticks/s, even on PAL.
    private static let ticksPerInterval = 120 / 60

    struct Mismatch: Error, Equatable {
        let demo, record: Int
        let expected, actual: DemoRecording.Screen
    }

    enum Invalid: Error { case range, unsupportedController }

    struct Input {
        let record: Int
        let step: CombatStep
        let seed: UInt32
        let controls: Set<Control>
        let running, aiming, action, light, map: Bool
        /// What is down for a menu.
        let menuButtons: Set<MenuButton>

        // Player_Controller. All retail PAL recordings use Press and keep
        // the left stick in the dead zone, so the D-pad owns movement.
        init(_ record: Int, _ frame: DemoRecording.Frame, _ keys: DemoRecording.Bindings) throws {
            let deadZone: Range<UInt8> = 64..<192
            guard keys.holdAim, deadZone.contains(frame.leftStick.x), deadZone.contains(frame.leftStick.y) else {
                throw Invalid.unsupportedController
            }
            self.record = record
            step = CombatStep(demoInterval: frame.interval)
            seed = frame.seed
            // A binding can name several buttons. Pressing any of them suffices.
            func pressed(_ mask: DemoRecording.Buttons) -> Bool {
                !frame.buttons.isDisjoint(with: mask)
            }

            var input: Set<Control> = []
            if pressed(.up) { input.insert(.forward) }
            if pressed(.right) { input.insert(.right) }
            if pressed(.down) { input.insert(.backward) }
            if pressed(.left) { input.insert(.left) }
            if pressed(keys.stepLeft) { input.insert(.stepLeft) }
            if pressed(keys.stepRight) { input.insert(.stepRight) }
            if pressed(keys.view) { input.insert(.farView) }
            controls = input
            running = pressed(keys.run) != keys.reverseRun
            aiming = pressed(keys.aim)
            action = pressed(keys.action)
            light = pressed(keys.light)
            map = pressed(keys.map)

            let menus: [(DemoRecording.Buttons, MenuButton)] = [
                (keys.enter, .enter), (keys.cancel, .cancel), (keys.action, .action),
                (keys.inventory, .inventory), (keys.map, .map), (.leftShoulder, .leftShoulder),
                (.rightShoulder, .rightShoulder),
            ]
            menuButtons = Set(menus.filter { pressed($0.0) }.map(\.1))
        }
    }

    private let recording: DemoRecording
    private let last: Int
    private var record: Int
    private var budget = 0

    init(_ recording: DemoRecording, records: ClosedRange<Int>? = nil) throws {
        self.recording = recording
        record = records?.lowerBound ?? 1
        last = records?.upperBound ?? recording.frames.count
        guard record >= 1, last <= recording.frames.count else { throw Invalid.range }
    }

    var finished: Bool { record > last }

    /// Integer 120 Hz units allow batching at different display rates.
    /// MainLoop uses the *recorded* interval for simulation, even on PAL.
    mutating func advance(
        ticks120: Int, screen: () -> DemoRecording.Screen,
        update: (Input) -> Void
    ) throws {
        precondition(ticks120 >= 0)
        guard !finished else { return }
        budget += ticks120
        while !finished {
            let frame = recording.frames[record - 1]
            let duration = frame.interval * Self.ticksPerInterval
            guard budget >= duration else { return }
            let actual = screen()
            guard actual == frame.expected else {
                throw Mismatch(demo: recording.id, record: record, expected: frame.expected, actual: actual)
            }
            update(try Input(record, frame, recording.bindings))
            record += 1
            budget -= duration
        }
    }
}
