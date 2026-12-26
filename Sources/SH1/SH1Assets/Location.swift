/// A place of the game: one of its 43 maps.
public struct Location: Hashable, Sendable {
    /// The map of the original that the location comes from.
    package let name: MapName

    package init(_ name: MapName) { self.name = name }
}

extension Location {
    public static let opening = Self(MapName(0, 0))
    public static let cafe = Self(MapName(0, 1))
    /// The insides of a few houses of the old town.
    public static let townHouses = Self(MapName(0, 2))
    /// The ground floor of the school with its courtyard, as Harry comes and in the nightmare.
    package static let school = Self(MapName(1, 0)), otherSchool = Self(MapName(1, 2))
    /// The upper floor of the nightmare, and the roof.
    package static let otherSchoolRoof = Self(MapName(1, 3))
    /// The school once Harry has woken up from it.
    package static let schoolAfter = Self(MapName(1, 6))
    /// The arena of the Split Head, under the school of the nightmare. Only Combat Test goes there.
    public static let boilerRoom = Self(MapName(1, 5))
    public static let town = Self(MapName(2, 0))
    /// The streets around the hospital and the police station, by day.
    package static let centralTown = Self(MapName(2, 2))
    /// The streets around the hospital in the other world.
    package static let otherTown = Self(MapName(4, 2))
    /// The nightmare of the shopping center. The hall of the Twinfeeler in it is an arena of Combat Test.
    public static let mall = Self(MapName(4, 3))
    /// The roof over the shopping center, the arena of the Floatstinger. Its story leads there as well.
    public static let roof = Self(MapName(4, 5))
    /// The sewer on the way to the resort area, the streets there by night, and the motel.
    package static let sewer = Self(MapName(5, 0)), resort = Self(MapName(5, 1)), motel = Self(MapName(5, 3))
    /// The resort area in the other world, the lighthouse there, and the sewer behind it.
    package static let otherResort = Self(MapName(6, 0)), lighthouse = Self(MapName(6, 2))
    package static let otherSewer = Self(MapName(6, 3))
    /// The merry-go-round of the amusement park, where Cybil waits under the parasite. The arena of Combat Test is the
    /// tent around it.
    public static let carousel = Self(MapName(6, 4))
    /// The last room of the game, where the Incubator waits.
    public static let nowhere = Self(MapName(7, 3))

    /// Every map that the game goes to, in the order of the story.
    public static let all = MapName.all.filter { !$0.isBlank }.map(Self.init)
    /// The places whose story has a port of its own, and the town. ``MapCode`` reads the others from the disc.
    public static let places: [Self] = [.opening, .cafe, .town]

    /// - Parameter code: The two numbers of a map, such as `1_02`.
    public init?(code: String) {
        let numbers = code.split(separator: "_").compactMap { Int($0) }
        guard numbers.count == 2, let location = Self.all.first(where: { $0.name == MapName(numbers[0], numbers[1]) })
        else { return nil }

        self = location
    }

    /// What people call the place. The disc has names only for the places where Harry can save, ``SaveTexts``, and one
    /// map can have several of them or none. Some maps share a title, but no ``code``.
    public var title: String {
        switch (name.chapter, name.section) {
        case (0, 0): "Crash site"
        case (0, 1): "Café 5to2"
        case (0, 2): "Bus, Store, Garage"
        case (1, 0), (1, 6): "School"
        case (1, 1): "School, upstairs"
        case (1, 2): "Other School"
        case (1, 3): "Other School, upstairs"
        case (1, 5): "Boiler room"
        case (2, 0): "Old Silent Hill"
        case (2, 1): "Church"
        case (2, 2): "Central Silent Hill"
        case (2, 4): "Police station"
        case (3, 0), (3, 6): "Hospital, reception"
        case (3, 1): "Hospital"
        case (3, 2), (3, 5): "Other Hospital"
        case (3, 3): "Other Hospital, 302"
        case (3, 4): "Other Hospital, office"
        case (4, 1): "Antique shop"
        case (4, 2): "Other Central Silent Hill"
        case (4, 3): "Shopping center"
        case (4, 4): "Other Hospital, reception"
        case (4, 5): "Shopping center, roof"
        case (5, 0): "Sewer"
        case (5, 1): "Resort area"
        case (5, 2): "Pool hall"
        case (5, 3): "Motel"
        case (6, 0): "Other Resort area"
        case (6, 1): "Boat"
        case (6, 2): "Lighthouse"
        case (6, 3): "Other Sewer"
        case (6, 4): "Merry-go-round"
        case (7, 0), (7, 1): "Nowhere"
        case (7, 2): "Nowhere, child's room"
        case (7, 3): "Nowhere, last room"
        default: "Map"
        }
    }

    /// The two numbers in the name of the map, such as `3-3`.
    public var code: String { "\(name.chapter)-\(name.section)" }

    /// Whether Combat Test has a fight here, in a place with no sky and no fog. See ``MapScene/isArena``.
    package var isArena: Bool { self == .boilerRoom || self == .nowhere || isDark }
    /// Whether nothing but Harry's flashlight lights the arena: presets 6 and 3 of WORLD_ENV_PRESETS.
    package var isDark: Bool { self == .mall || self == .roof || self == .carousel }
    /// `g_ActiveCollisionTriggers` during the fight, the parts of the collision that are there. Bit 0 is the map
    /// itself. Bit 1 in the mall is the wall that breaks after the fight. Bit 2 on the roof is the stairs that have
    /// fallen down when the fight begins. Bit 1 at the merry-go-round is the entrance, which has closed behind Harry.
    package var arenaSurfaces: Int {
        switch self {
        case .mall, .carousel: 0b011
        case .roof: 0b101
        default: 0b001
        }
    }

    /// Whether this is one of the four maps called nowhere.
    package var isInLastChapter: Bool { name.chapter == 7 }

    /// Whether the story of the map is written out in SHR. See ``MapStory`` for the others.
    package var hasOwnStory: Bool { self == .opening || self == .cafe }

    /// Whether SHR has the snow and the rain of the map. Each map has code of its own that keeps them out of its houses.
    package var hasWeather: Bool {
        Self.places.contains(self)
            || [.townHouses, .school, .schoolAfter, .centralTown, .resort, .motel].contains(self) || isHospitalOfFog
            || hasRain
    }

    /// Whether this is one of the three maps of the hospital with windows to the street: MAP3_S00, S01 and S06.
    package var isHospitalOfFog: Bool { name.chapter == 3 && [0, 1, 6].contains(name.section) }

    /// Whether the code of the map can draw rain and snow, among those of ``hasWeather``.
    package var hasRain: Bool {
        [.opening, .otherSchool, .otherSchoolRoof, .otherTown, .mall, .sewer, .otherResort, .otherSewer].contains(self)
    }
    package var hasSnow: Bool { hasWeather && (!hasRain || self == .opening || self == .otherResort) }
    /// Whether the rain can be heard: the maps that Particle_SoundUpdate names.
    package var hasRainSound: Bool { [.opening, .otherSchool, .otherSchoolRoof, .otherTown].contains(self) }
    /// Whether the rain only drips from a vault: MAP5_S00 and MAP6_S03.
    package var hasDrips: Bool { self == .sewer || self == .otherSewer }

    /// The map that a door leads to, by its number in the event rows. Nil for one that the game does not have.
    package init?(mapID: Int) {
        guard MapName.all.indices.contains(mapID) else { return nil }

        self.init(MapName.all[mapID])
    }

    /// The sectors that a location with a story of its own or a fight needs. Nil for all the sectors of the area.
    ///
    /// - Parameter withStory: Harry can walk through the whole mall in the story, and fights in one hall of it.
    func files(withStory: Bool) -> [String]? {
        switch self {
        case .opening:
            [
                "FE01", "FE02", "FE03", "FF02", "FF03", "FF04", "FF05",
                "0002", "0003", "0004", "0005",
                // The alley behind the gate, stored as three separate rooms.
                "FD05", "FD06", "FB05", "F905", "F906",
            ].map { "THR" + $0 }
        case .cafe: ["THR0006", "THRFF06"]
        case .boilerRoom: ["SU00FF"]
        // The hall goes over the border of two sectors. The map has none next to them.
        case .mall: withStory ? nil : ["SPU0203", "SPU0303"]
        // The two halves of the roof.
        case .roof: withStory ? nil : ["SPUFC02", "SPUFD02"]
        case .carousel: withStory ? nil : ["APU0002"]
        // The room of the fight. The others belong to the endings.
        case .nowhere: withStory ? nil : ["ER03FD"]
        default: nil
        }
    }
}
