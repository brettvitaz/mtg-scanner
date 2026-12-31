/// Native destinations; capture tabs open their workflow directly.
enum AppTab: Int, CaseIterable {
    case table
    case station
    case results
    case library
    case settings

    var usesCamera: Bool { self == .table || self == .station }
}
