import SH1Assets

/// The lock on the gate of the bridge control room, which only the town has.
extension World {
    /// EventFlag_167: the chains are off the gate. EventFlag_168: so is the lock.
    private static let chainsFlag = 167, brokenLockFlag = 168

    /// Player_Update of MAP2_S00, for each picture.
    mutating func watchPadlock() {
        guard map.location == .town, let scene = encounter?.scene else { return }

        let lock = (scene.enemies[Padlock.slot] as? Padlock)?.healthQ12
        let canBreak =
            scene.isArmed && events.flags.contains(Self.chainsFlag) && !events.flags.contains(Self.brokenLockFlag)
        let change = visit?.padlock.look(
            harry: CombatSpace.native(player.position), lock: lock, canBreak: canBreak)

        switch change {
        case .appears(let health):
            encounter?.scene.put(Padlock(health: health), in: Padlock.slot)
        case .leaves:
            encounter?.scene.put(AbsentEnemy(), in: Padlock.slot)
        case .breaks:
            encounter?.scene.put(AbsentEnemy(), in: Padlock.slot)
            events.setFlag(Self.brokenLockFlag)
        case nil:
            encounter?.scene.direct(Padlock.self) { $0.settle() }
        }
    }
}
