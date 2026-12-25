import SH1Assets

/// What the mods know about the surfaces of the current interior.
struct RoomSurfaces {
    struct Group {
        let corners: [MapScene.Corner]
        /// Nil where the light of the room does not reach, and without such a light.
        let finish: RoomLighting.Finish?
        let detail: RoomDetail.Surface?
    }

    private let room: RoomLighting?
    private let details: [TexturePalette: RoomDetail.Surface]
    private let palettes: [String: Set<Int>]

    init(_ room: RoomLighting?, detail: RoomDetail?) {
        self.room = room
        details = Dictionary((detail?.surfaces ?? []).map { ($0.palette, $0) }) { first, _ in first }

        let known = (room.map { Array($0.finishes.keys) } ?? []) + details.keys
        palettes = Dictionary(grouping: known, by: \.page).mapValues { Set($0.map(\.index)) }
    }

    /// Keeps a triangle in one draw. The palettes that no mod knows share a group.
    func groups(_ corners: [MapScene.Corner], batch: MapScene.Batch) -> [Group] {
        let isInside = room?.outside.contains(batch.texture) == false
        return batch.groups(corners, by: palettes[batch.texture] ?? []).map { index, corners in
            let palette = index.map { TexturePalette(batch.texture, $0) }
            let finish = palette.flatMap { room?.finishes[$0] } ?? .matte
            return Group(
                corners: corners, finish: isInside ? finish : nil, detail: palette.flatMap { details[$0] })
        }
    }
}
