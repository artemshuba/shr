extension Library {
    /// The way into a map: the first door of another map that leads there. Nil for the first map, and for one that
    /// Harry never comes to.
    package func entrance(of map: MapName) throws -> RoomEntry? {
        guard let number = MapName.all.firstIndex(of: map) else { return nil }

        for name in MapName.all where name != map && !name.isBlank {
            for event in try MapEvent.decode(file(name.file)) {
                if case .map(number, let entry, _) = event.target { return entry }
            }
        }
        return nil
    }
}
