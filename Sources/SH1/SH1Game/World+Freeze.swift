import SH1Assets

/// SysState_ReadMessage_Update and Event_ItemTake. Text can hold `g_DeltaTime` at zero, and then only the text goes on:
/// Harry keeps his pose, and the enemies, the weather and the light wait.
extension World {
    /// AreaTransitionFlag_UnfreezeWorld of a message row.
    private static let unfreezeBit = 1

    /// Whether the text on the screen holds the world.
    var isFrozen: Bool {
        guard menu == nil else { return true }

        return switch script {
        case .message where !isCallback:
            (activeEvent?.transitionFlags ?? 0) & Self.unfreezeBit == 0 && canFreeze
        case .item, .remark: canFreeze
        // Event_PaperMapTake stops the time whoever is there.
        case .foundMap: true
        case .program(let scene): scene.holdsTime
        default: false
        }
    }

    /// The world stops only for an enemy that lives. SysFlag_NoEventWorldFreeze, from the end of the talk in the café to
    /// the fight, keeps it going even then.
    private var canFreeze: Bool {
        guard cafe == nil || events.flags.contains(CafeFlag.fightBegan) else { return false }

        let isFighting = encounter?.scene.enemies.contains { $0.healthQ12 > 0 && !($0 is Padlock) } == true
        return sleepingChildren > 0 || isFighting
    }

    /// A callback with a text of its own never touches the time.
    private var isCallback: Bool { activeEvent?.callback != nil }

    mutating func advanceFrozen(raw: Int) {
        // Nothing moves between two ticks either.
        previousStep = nil
        switch script {
        case .item(let scene): advance(scene, raw: raw)
        case .message(let scene): advanceMessage(scene, raw: raw)
        case .remark(let scene): advance(scene, raw: raw)
        case .foundMap(let scene): advance(scene, raw: raw)
        case .program(let scene): advance(scene, raw: raw)
        default: break
        }
    }
}
