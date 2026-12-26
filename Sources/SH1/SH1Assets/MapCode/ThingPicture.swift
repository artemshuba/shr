/// Things that a scene turns before the camera of the inventory, in the place of the world: ItemScreen_ItemDraw.
package struct ThingPicture: Sendable, Equatable {
    /// The numbers are those of the disc: Q8 metres with Y down, and 4096 units to a turn.
    package struct Thing: Sendable, Equatable {
        /// The number of the file with the model, and its object there.
        package let file, part: Int
        package let texture: Texture
        /// The camera looks along Z from -10240.
        package let position: SIMD3<Int>
        package let turn: SIMD3<Int>
        /// Q12
        package let scale: Int
        /// `GsF_LIGHT`: where the light goes, and its color from 0 to 255.
        package let light: Light
    }

    /// The picture on a thing, and where the game has put it in the memory of the screen.
    package struct Texture: Sendable, Equatable {
        /// The number of the file.
        package let file: Int
        /// The texel in the page of the screen where it begins.
        package let origin: SIMD2<Int>
        /// The row of the screen with its first palette.
        package let firstRow: Int
    }

    package struct Light: Sendable, Equatable {
        package let direction, color: SIMD3<Int>
    }

    /// A triangle or a square that adds its light to the picture. The corners count from its middle.
    package struct Shape: Sendable, Equatable {
        package struct Corner: Sendable, Equatable {
            package let point: SIMD2<Int>
            /// From 0 to 255.
            package let color: SIMD3<Int>
        }

        package let corners: [Corner]
    }

    package var things = [Thing]()
    package var shapes = [Shape]()
    /// Q12: what reaches every face.
    package var ambient = 0
    /// How far away the screen is, in pixels.
    package var projection = 0

    package init() {}
}
