import Foundation
import SH1Assets

/// The paper map over the whole screen: GameState_PaperMapScreen_Update. One tick is one picture of the PAL original.
package struct PaperMapScreen: Sendable {
    /// `gameStateSteps[0]`
    private enum Step: Sendable, Equatable {
        /// 0 and 1
        case start
        /// 2
        case show
        /// 3: the map of another floor follows.
        case change(Int)
        /// 4 for a game that goes on, and func_80066D90 on the way back to the inventory.
        case leave, darken(pictures: Int)
    }

    /// What the picture shows of the map.
    package struct View: Sendable, Equatable {
        /// The upper left corner, in pixels of the map. One of them is two half-lines high.
        package let scroll: SIMD2<Int>
        /// Q12: how much of the map there is on the screen.
        package let scale: Int
    }

    /// Q12.
    private static let one = 4096
    private static let zoomStep = 196
    private static let screen = SIMD2(320, 240)
    /// The map comes closer to a point a little below Harry and to his right.
    private static let zoomOffset = SIMD2(80, 60)
    /// How far the stick moves the map in a picture.
    private static let stickGain = 16384, stickDivisor = 75
    /// Every picture draws one of the two fields darker, by this many of 255 levels.
    private static let darkeningPictures = 63, darkeningLevels = 8

    /// The map on the screen, by `e_PaperMapIdx`.
    package private(set) var page: Int
    package private(set) var view = View(scroll: .zero, scale: one)
    /// The floors above and below that Harry has a map of, as far as arrows point to them.
    package private(set) var above: Int?
    package private(set) var below: Int?
    /// Nil on a map of another place, and while a shoulder button hides him.
    package private(set) var harry: PaperMapPlace?
    /// How many of 255 levels every color has lost.
    package private(set) var darkness = 0
    private(set) var effects = [MenuEffect]()

    private let places: [Int: PaperMapPlace]
    private let owned: Set<Int>
    private let tables: PaperMapTables?
    /// Whether the inventory has opened the map.
    let isFromInventory: Bool
    private var step = Step.start
    /// `screenPosX` and `screenPosY` in Q12. Nil until the map has come closer.
    private var center: SIMD2<Int>?
    /// Q12: one for the whole map.
    private var size = one
    private var isZoomed = false

    /// - Parameters:
    ///   - page: The map of the place where Harry is.
    ///   - harry: Where he is on it.
    ///   - owned: The maps that he has.
    init(
        page: Int, harry: PaperMapPlace?, owned: Set<Int>, tables: PaperMapTables?, isFromInventory: Bool
    ) {
        self.page = page
        places = harry.map { [page: $0] } ?? [:]
        self.owned = owned
        self.tables = tables
        self.isFromInventory = isFromInventory
    }

    package var marks: [PaperMapTables.Mark] { tables?.marks(on: page) ?? [] }

    mutating func tick(_ pad: MenuPad, screen: BlackScreen) {
        effects = []
        frameView()
        let isHidden = pad.held.contains(.leftShoulder) || pad.held.contains(.rightShoulder)
        harry = isHidden ? nil : places[page]
        above = nil
        below = nil

        switch step {
        case .start:
            effects = [.call(.paper), .fade(.reveals)]
            step = .show
        case .show:
            if screen.isClear && !isZoomed && size == Self.one {
                above = tables?.above(page).flatMap { owned.contains($0) ? $0 : nil }
                below = tables?.below(page).flatMap { owned.contains($0) ? $0 : nil }
            }
            read(pad)
        case .change(let next):
            guard screen.isBlack else { return }

            page = next
            harry = nil
            step = .start
        case .leave:
            if screen.isBlack { effects = [.leave] }
        case .darken(let pictures):
            darkness = min(255, pictures * Self.darkeningLevels / 2)
            step = .darken(pictures: pictures + 1)
            if pictures == Self.darkeningPictures { effects = [.leave] }
        }
    }

    /// The numbers are unsigned in the original, but never less than zero.
    private mutating func frameView() {
        let scroll = center.map { center in
            SIMD2(Self.scroll(center.x, size), Self.scroll(center.y, size))
        }
        view = View(scroll: scroll ?? .zero, scale: size / 2 + Self.one / 2)
    }

    private static func scroll(_ center: Int, _ size: Int) -> Int { (center - (center * size) >> 12) >> 12 }

    private mutating func read(_ pad: MenuPad) {
        if pad.hasClicked(.cancel) || !isFromInventory && pad.hasClicked(.map) {
            effects.append(.call(.paper))
            if isFromInventory {
                step = .darken(pictures: 0)
            } else {
                effects.append(.fade(.covers))
                step = .leave
            }
            return
        }

        if pad.hasClicked(.enter) {
            isZoomed.toggle()
            if isZoomed && center == nil {
                let point = pointOfInterest &+ Self.zoomOffset, limit = Self.screen / 2
                center = SIMD2(point.x.clamped(0...limit.x), point.y.clamped(0...limit.y)) &* Self.one
            }
        }
        guard isZoomed else {
            if size == Self.one { changeFloor(pad) } else { size = min(size + Self.zoomStep, Self.one) }
            return
        }

        size = max(size - Self.zoomStep, 0)
        guard let old = center else { return }

        let way = pad.stick &* Self.stickGain / Self.stickDivisor, limit = Self.screen &* Self.one / 2
        center = [(old.x + way.x).clamped(0...limit.x), (old.y + way.y).clamped(0...limit.y)]
    }

    /// Both coordinates share a word in the original, where a negative one takes a pixel from the other.
    private var pointOfInterest: SIMD2<Int> {
        guard let point = places[page]?.point else { return .zero }

        return point.x < 0 ? point &- [0, 1] : point
    }

    private mutating func changeFloor(_ pad: MenuPad) {
        let wanted =
            if pad.hasClicked(.up), let next = tables?.above(page), owned.contains(next) {
                next
            } else if pad.hasClicked(.down), let next = tables?.below(page), owned.contains(next) {
                next
            } else {
                Int?.none
            }
        guard let wanted else { return }

        effects.append(.fade(.covers))
        center = nil
        step = .change(wanted)
    }
}
