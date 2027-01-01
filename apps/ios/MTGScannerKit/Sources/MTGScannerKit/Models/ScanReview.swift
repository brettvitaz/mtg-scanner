import SwiftUI

/// What the person decided when comparing a scanned card with the real one.
enum ScanReview: String {
    case accepted
    /// The recognized card is wrong and needs follow-up. The card stays in Results.
    case rejected

    var title: String { self == .accepted ? "Accepted" : "Rejected" }
    var symbol: String { self == .accepted ? "checkmark.circle.fill" : "xmark.circle.fill" }
    var color: Color { self == .accepted ? .green : .red }
}

enum ScanReviewFilter: String, CaseIterable, Identifiable {
    case notVerified = "Not Verified"
    case accepted = "Accepted"
    case rejected = "Rejected"

    var id: Self { self }

    func includes(_ item: CollectionItem) -> Bool {
        switch self {
        case .notVerified: item.review == nil
        case .accepted: item.review == .accepted
        case .rejected: item.review == .rejected
        }
    }
}

extension CollectionItem {
    var isInResults: Bool { collection == nil && deck == nil }

    var review: ScanReview? {
        get { reviewStatus.flatMap(ScanReview.init) }
        set { reviewStatus = newValue?.rawValue }
    }
}
