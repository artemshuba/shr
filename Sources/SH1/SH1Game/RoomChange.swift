import SH1Assets

/// SysState_LoadArea_Update and the GameBoot_InGameStartup steps for another room of the map.
struct RoomChange: Sendable {
    let entry: RoomEntry
    private var picture = LoadingShade()

    init(_ entry: RoomEntry) {
        self.entry = entry
    }

    var isStarting: Bool { picture.isStarting }

    /// See ``LoadingShade/lostLevels``.
    var lostLevels: Int { picture.lostLevels }

    /// Returns true when the new room can appear.
    mutating func tick(raw: Int) -> Bool { picture.tick(raw: raw) }
}
