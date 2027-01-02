import Foundation
import UIKit

enum ResultScanEvidence {
    static func prepare(image: UIImage) -> Data? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let ratio = min(1, 1000 / max(pixels.width, pixels.height))
        let size = CGSize(width: pixels.width * ratio, height: pixels.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let normalized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return normalized.jpegData(compressionQuality: 0.85)
    }
}

extension CollectionItem {
    var resultScanImage: UIImage? {
        guard collection == nil, deck == nil, let resultScanJPEG else { return nil }
        return UIImage(data: resultScanJPEG)
    }

    /// Keeps the picture, so that Results can show it beside the card.
    func attachResultEvidence(payload: RecognitionImagePayload) {
        resultScanJPEG = payload.contentType == "image/jpeg"
            ? payload.uploadData
            : ResultScanEvidence.prepare(image: payload.displayImage)
    }
}
