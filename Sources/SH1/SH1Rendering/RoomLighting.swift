import simd

/// The light of one interior, placed by hand for ``LightingMode/enhanced``.
///
/// The original paints the light of a room into its textures. This describes where it comes from instead. Positions
/// are in metres in the coordinates of the disc's map, and colors are linear.
package struct RoomLighting: Sendable {
    /// An opening that lets the daylight in, or the opening of a lamp. It shines to one side.
    package struct Panel: Sendable {
        let middle, direction: SIMD3<Float>
        /// Across and along the panel. The first edge is level.
        let size: SIMD2<Float>
        let color: SIMD3<Float>

        /// - Parameters:
        ///   - middle: In front of the frame, blinds and glass, because they would stop the light.
        ///   - color: The light that leaves the panel, so a larger one lights the room more.
        package init(middle: SIMD3<Float>, direction: SIMD3<Float>, size: SIMD2<Float>, color: SIMD3<Float>) {
            self.middle = middle
            self.direction = direction
            self.size = size
            self.color = color
        }
    }

    /// The brightest part of the sky. It throws the shapes of the windows on the floor, and the visible shadows.
    package struct Sky: Sendable {
        let toward, color: SIMD3<Float>

        /// - Parameter toward: Where the light comes from, of any length.
        package init(toward: SIMD3<Float>, color: SIMD3<Float>) {
            self.toward = simd_normalize(toward)
            self.color = color
        }
    }

    /// The air of the room. The street behind the windows keeps the fog of the original.
    package struct Haze: Sendable {
        let color: SIMD3<Float>
        let density, start: Float

        package init(color: SIMD3<Float>, density: Float, start: Float) {
            self.color = color
            self.density = density
            self.start = start
        }
    }

    /// A box that only throws a shadow. The walls of a map are as thin as paper, and daylight leaks along their lower edge.
    package struct Wall: Sendable {
        let low, high: SIMD3<Float>

        package init(from low: SIMD3<Float>, to high: SIMD3<Float>) {
            self.low = low
            self.high = high
        }
    }

    /// How a surface returns the light.
    package struct Finish: Sendable {
        static let matte = Finish(roughness: 0.85, specular: 0.35)
        /// The disc smooths normals around hems and cuffs, and a reflection would shine there as a rim.
        static let cloth = Finish(roughness: 1, specular: 0, isPainted: false)

        let roughness, specular: Float
        /// Whether the texture holds light of the room. That of a character does not.
        let isPainted: Bool

        /// - Parameters:
        ///   - roughness: Between a mirror at 0 and chalk at 1.
        ///   - specular: The strength of the reflection, where 1 is that of plastic.
        package init(roughness: Float, specular: Float) {
            self.init(roughness: roughness, specular: specular, isPainted: true)
        }

        private init(roughness: Float, specular: Float, isPainted: Bool) {
            self.roughness = roughness
            self.specular = specular
            self.isPainted = isPainted
        }
    }

    let sky: Sky
    let panels: [Panel]
    let walls: [Wall]
    /// The inside of the room.
    let volume: (low: SIMD3<Float>, high: SIMD3<Float>)
    /// The share of the light that the walls, the floor and the furniture throw back.
    let bounce: SIMD3<Float>
    /// What is left where no light arrives.
    let rest: SIMD3<Float>
    let haze: Haze
    /// The textures of what stands outside. It keeps the light of the street.
    let outside: Set<String>
    let unpainting: Float
    /// The surfaces that are not matte.
    let finishes: [TexturePalette: Finish]

    /// - Parameters:
    ///   - rest: So that nothing important disappears in the dark.
    ///   - unpainting: How far the light and shadows in the textures are evened out, from 0 to 1.
    package init(
        sky: Sky, panels: [Panel], walls: [Wall] = [], volume: (low: SIMD3<Float>, high: SIMD3<Float>),
        bounce: SIMD3<Float>, rest: SIMD3<Float>, haze: Haze, outside: Set<String>, unpainting: Float,
        finishes: [TexturePalette: Finish] = [:]
    ) {
        self.sky = sky
        self.panels = panels
        self.walls = walls
        self.volume = volume
        self.bounce = bounce
        self.rest = rest
        self.haze = haze
        self.outside = outside
        self.unpainting = unpainting
        self.finishes = finishes
    }
}
