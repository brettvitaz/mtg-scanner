/// Native destinations; capture tabs open their workflow directly.
enum AppTab: Int, CaseIterable {
    case table
    case station
    case results
    case library
    case settings

    var usesCamera: Bool { camera != nil }

    var camera: AutoScanCamera? {
        switch self {
        case .table: AutoScanCamera(for: .scan)
        case .station: AutoScanCamera(for: .auto)
        case .results, .library, .settings: nil
        }
    }
}
