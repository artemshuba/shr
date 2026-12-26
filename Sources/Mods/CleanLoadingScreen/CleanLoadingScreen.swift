import SH1Rendering

/// Lets Harry run through the black without a trail behind him. His last picture still fades as in the original.
struct CleanLoadingScreen: LoadingMod {
    let title = "Clean Loading Screen"

    func change(_ style: inout RunStyle) { style.hasTrail = false }
}
