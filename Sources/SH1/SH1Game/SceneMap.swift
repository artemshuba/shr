import SH1Assets

/// A paper map in a scene, with what the scene draws over it.
package struct SceneMap: Equatable, Sendable {
    /// What Harry has written on the map.
    package struct Marks: Equatable, Sendable {
        /// By `e_PaperMapIdx`.
        package let map: Int
        package let marks: [PaperMapTables.Mark]
        /// The share of the ink, of 128.
        package let shade: Int
        package let view: ProgramRequest.MapView
    }

    /// The blue frames that lead from one part of the map to another.
    package struct Frames: Equatable, Sendable {
        /// Q12. Below zero for frames that stand still.
        package let progress: Int
        package let from, to: ProgramRequest.Box
    }

    /// The number of its picture among the files.
    package let file: Int
    package let view: ProgramRequest.MapView
    package internal(set) var marks = [Marks]()
    /// Harry's arrow. Nil for a map without it.
    package internal(set) var harry: PaperMapPlace?
    package internal(set) var frames: Frames?
}
