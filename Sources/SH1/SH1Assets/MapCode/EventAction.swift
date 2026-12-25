/// What a function of a map does with one of the event functions that all maps share.
package struct EventAction: Sendable, Equatable {
    package enum Scene: Sendable, Equatable {
        /// Pages after a sound at a place, in metres on the axes of the renderer: Event_DisplayMapMsgWithSfx.
        case remark(message: Int, sound: Int, place: SIMD3<Float>)
        /// A picture on the whole screen, with pages over it: Event_DisplayBgTexture, Event_DisplayMapMsgWithBg and
        /// Event_DisplayMapMsgWithDimmedBg.
        case picture(PictureScene)
        /// The question whether Harry takes a thing: Event_ItemTake.
        case item(Int, count: Int, flag: Int, message: Int)
        /// The same for medicine and ammunition: Event_CommonItemTake.
        case supply(Supply, flag: Int)
        /// The question whether he takes a paper map: Event_PaperMapTake.
        case paperMap(Int, flag: Int, message: Int)
    }

    /// `e_CommonPickupItemId`
    package enum Supply: Int, Sendable {
        case firstAidKit = 0, healthDrink, ampoule, handgunBullets, rifleShells, shotgunShells

        package var item: StoryItem {
            switch self {
            case .firstAidKit: .firstAidKit
            case .healthDrink: .healthDrink
            case .ampoule: .ampoule
            case .handgunBullets: .handgunBullets
            case .rifleShells: .rifleShells
            case .shotgunShells: .shotgunShells
            }
        }

        /// How much Harry finds in one place.
        package var count: Int {
            switch self {
            case .firstAidKit, .healthDrink, .ampoule: 1
            case .handgunBullets: 15
            case .rifleShells, .shotgunShells: 6
            }
        }

        /// Whether an easy game doubles the count.
        package var isAmmunition: Bool {
            switch self {
            case .firstAidKit, .healthDrink, .ampoule: false
            case .handgunBullets, .rifleShells, .shotgunShells: true
            }
        }

        /// The question, one of those that every map has in the same places.
        package var message: Int { Self.firstMessage + rawValue }

        /// MapMsgIdx_FirstAidSelect
        private static let firstMessage = 6
    }

    package let scene: Scene
    /// The things that Harry uses up.
    package let usedItems: [Int]
    /// The flags that the function changes on its own.
    package let setFlags, clearedFlags: Set<Int>
}
