/// A thing that Harry can carry, by its `e_InvItemId`.
package struct StoryItem: RawRepresentable, Hashable, Sendable {
    /// INV_ITEM_GROUP
    package enum Group: Sendable {
        case medicine, thing, melee, gun, ammunition
    }

    package static let healthDrink = Self(rawValue: 32)
    package static let firstAidKit = Self(rawValue: 33)
    package static let ampoule = Self(rawValue: 34)

    package static let lobbyKey = Self(rawValue: 64)
    package static let houseKey = Self(rawValue: 65)
    package static let keyOfLion = Self(rawValue: 66)
    package static let keyOfWoodman = Self(rawValue: 67)
    package static let keyOfScarecrow = Self(rawValue: 68)
    package static let libraryReserveKey = Self(rawValue: 69)
    package static let classroomKey = Self(rawValue: 70)
    package static let gordonKey = Self(rawValue: 71)
    package static let drawbridgeKey = Self(rawValue: 72)
    package static let basementKey = Self(rawValue: 73)
    package static let basementStoreroomKey = Self(rawValue: 74)
    package static let examinationRoomKey = Self(rawValue: 75)
    package static let antiqueShopKey = Self(rawValue: 76)
    package static let sewerKey = Self(rawValue: 77)
    package static let keyOfOphiel = Self(rawValue: 78)
    package static let keyOfHagith = Self(rawValue: 79)
    package static let keyOfPhaleg = Self(rawValue: 80)
    package static let keyOfBethor = Self(rawValue: 81)
    package static let keyOfAratron = Self(rawValue: 82)
    package static let noteToSchool = Self(rawValue: 83)
    package static let noteDoghouse = Self(rawValue: 84)
    package static let pictureCard = Self(rawValue: 85)
    package static let sewerExitKey = Self(rawValue: 87)
    package static let channelingStone = Self(rawValue: 88)
    package static let chemical = Self(rawValue: 96)
    package static let goldMedallion = Self(rawValue: 97)
    package static let silverMedallion = Self(rawValue: 98)
    package static let rubberBall = Self(rawValue: 99)
    package static let flauros = Self(rawValue: 100)
    package static let plasticBottle = Self(rawValue: 101)
    package static let unknownLiquid = Self(rawValue: 102)
    package static let plateOfTurtle = Self(rawValue: 103)
    package static let plateOfHatter = Self(rawValue: 104)
    package static let plateOfCat = Self(rawValue: 105)
    package static let plateOfQueen = Self(rawValue: 106)
    package static let bloodPack = Self(rawValue: 107)
    package static let disinfectingAlcohol = Self(rawValue: 108)
    package static let lighter = Self(rawValue: 109)
    package static let videoTape = Self(rawValue: 110)
    package static let kaufmannKey = Self(rawValue: 112)
    package static let receipt = Self(rawValue: 113)
    package static let safeKey = Self(rawValue: 114)
    package static let magnet = Self(rawValue: 115)
    package static let motorcycleKey = Self(rawValue: 116)
    package static let birdCageKey = Self(rawValue: 117)
    package static let pliers = Self(rawValue: 118)
    package static let screwdriver = Self(rawValue: 119)
    package static let camera = Self(rawValue: 120)
    package static let ringOfContract = Self(rawValue: 121)
    package static let stoneOfTime = Self(rawValue: 122)
    package static let amuletOfSolomon = Self(rawValue: 123)
    package static let crestOfMercury = Self(rawValue: 124)
    package static let ankh = Self(rawValue: 125)
    package static let daggerOfMelchior = Self(rawValue: 126)
    package static let diskOfOuroboros = Self(rawValue: 127)

    package static let knife = Self(rawValue: 128)
    package static let pipe = Self(rawValue: 129)
    package static let drill = Self(rawValue: 130)
    package static let hammer = Self(rawValue: 132)
    package static let chainsaw = Self(rawValue: 133)
    package static let katana = Self(rawValue: 134)
    package static let axe = Self(rawValue: 135)

    package static let handgun = Self(rawValue: 160)
    package static let rifle = Self(rawValue: 161)
    package static let shotgun = Self(rawValue: 162)
    package static let hyperBlaster = Self(rawValue: 163)

    package static let handgunBullets = Self(rawValue: 192)
    package static let rifleShells = Self(rawValue: 193)
    package static let shotgunShells = Self(rawValue: 194)

    package static let flashlight = Self(rawValue: 224)
    package static let radio = Self(rawValue: 225)
    package static let gasoline = Self(rawValue: 226)

    /// The numbers of a group.
    private static let groupSize = 32
    /// What Harry can take in the café.
    static let cafe: [Self] = [.knife, .flashlight, .radio, .healthDrink]

    package let rawValue: Int

    package var group: Group {
        switch rawValue / Self.groupSize {
        case 1: .medicine
        case 4: .melee
        case 5: .gun
        case 6: .ammunition
        default: .thing
        }
    }
    /// Keys and everything else that is gone once Harry has used it.
    package var isSpentByUse: Bool {
        (Self.lobbyKey.rawValue..<Self.knife.rawValue).contains(rawValue) || self == .gasoline
    }

    package init(rawValue: Int) { self.rawValue = rawValue }
}
