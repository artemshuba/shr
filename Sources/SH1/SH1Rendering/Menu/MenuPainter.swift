import Foundation
import SH1Assets
import SH1Game

/// The picture of the menu that covers the world.
///
/// The original has 320 pixels in a row, and twice as many lines in the inventory and on the paper map as on the list
/// of saves. A fine picture shows the same shapes with four times as many pixels in a row.
@MainActor
package final class MenuPainter {
    /// What the last picture shows. The paper map alone does not change with every one of the original.
    private enum Shown: Equatable {
        case inventory(frame: Int)
        case map(MapState)
        case saves(frame: Int)
        case options(frame: Int)
        case results(frame: Int)
    }

    private struct MapState: Equatable {
        let page: Int
        let view: PaperMapScreen.View
        let harry: PaperMapPlace?
        let above, below: Int?
        let darkness: Int
    }

    package struct Picture {
        package let width, height: Int
        package let rgba: Data
    }

    private let inventory: InventoryPainter
    private let map: MapPainter
    private let saves: SavePainter
    private let options: OptionsPainter
    private let results: ResultsPainter
    private var shown: Shown?
    private var wasFine = false

    package init(_ assets: MenuAssets) {
        let font = MenuFont(assets.font), items = MenuItemPainter { assets.model(of: $0) }
        inventory = InventoryPainter(assets, font: font, items: items)
        map = MapPainter(assets)
        saves = SavePainter(assets.saveTexts, background: assets.saveBackground, font: font)
        options = OptionsPainter(assets.options)
        results = ResultsPainter(assets, font: font, items: items)
    }

    /// The menu is gone. The next one starts with a picture of its own.
    package func forget() { shown = nil }

    /// - Parameter isFine: Whether the picture has more pixels than the original.
    /// - Returns: Nil while the last picture is still right.
    package func picture(of world: World, isFine: Bool) -> Picture? {
        let next = Self.state(of: world)
        guard next != shown || isFine != wasFine else { return nil }

        shown = next
        wasFine = isFine
        if let screen = world.optionsScreen { return options.picture(of: screen, isFine: isFine) }

        let isLow = world.saveScreen != nil
        var canvas = ScreenCanvas(
            rows: isLow ? SavePainter.rows : InventoryPainter.rows,
            scale: !isFine ? [1, 1] : isLow ? [4, 4] : [4, 2])
        if let screen = world.inventoryScreen {
            inventory.paint(screen, on: &canvas)
        } else if let screen = world.mapScreen {
            map.paint(screen, marks: world.mapMarks, on: &canvas)
        } else if let screen = world.saveScreen {
            saves.paint(screen, on: &canvas)
        } else if let screen = world.resultsScreen {
            results.paint(screen, on: &canvas)
        }
        return Picture(width: canvas.width, height: canvas.height, rgba: canvas.rgba)
    }

    private static func state(of world: World) -> Shown? {
        if let screen = world.inventoryScreen { return .inventory(frame: screen.frame) }
        if let screen = world.optionsScreen { return .options(frame: screen.frame) }
        if let screen = world.saveScreen { return .saves(frame: screen.frame) }
        if let screen = world.resultsScreen { return .results(frame: screen.frame) }

        return world.mapScreen.map {
            .map(
                MapState(
                    page: $0.page, view: $0.view, harry: $0.harry, above: $0.above, below: $0.below,
                    darkness: $0.darkness))
        }
    }
}
