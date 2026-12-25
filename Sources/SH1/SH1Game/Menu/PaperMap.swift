/// The paper maps by their numbers: `e_PaperMapIdx`.
enum PaperMap: Int, Sendable {
    case otherPlaces, oldTown, centralTown, otherCentralTown, resortTown
    case schoolBasement, schoolGround, schoolUpper, schoolRoof
    case otherSchoolBasement, otherSchoolGround, otherSchoolUpper, otherSchoolRoof
    case sewer, lowerSewer, otherSewer
    case hospitalBasement, hospitalGround, hospitalSecond, hospitalThird
    case otherHospitalBasement, otherHospitalGround, otherHospitalSecond, otherHospitalThird
}
