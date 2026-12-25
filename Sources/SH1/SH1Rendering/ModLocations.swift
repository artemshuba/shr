import SH1Assets

/// Where a ``StreetMod`` works.
package enum ModLocations: Sendable {
    case everywhere
    case only(Set<Location>)

    func contains(_ location: Location) -> Bool {
        switch self {
        case .everywhere: true
        case .only(let locations): locations.contains(location)
        }
    }
}
