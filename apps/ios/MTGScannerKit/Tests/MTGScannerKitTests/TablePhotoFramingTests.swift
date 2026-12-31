import ImageIO
import UIKit
import XCTest
@testable import MTGScannerKit

/// The preview fills the screen, so it hides the edges of the camera photo. Cards there must not count.
@MainActor
final class TablePhotoFramingTests: XCTestCase {
    private let photoSize = CGSize(width: 108, height: 192)

    func testAWideScreenKeepsTheMiddleOfATallPhoto() throws {
        let payload = try makePayload()
        let visible = payload.visible(inPreviewAspect: 1.2)
        XCTAssertEqual(visible.displayImage.size, CGSize(width: 108, height: 90))
        XCTAssertEqual(try color(of: visible.displayImage), .green, "The hidden edges are red")
        XCTAssertEqual(UIImage(data: visible.uploadData)?.size, visible.displayImage.size)
    }

    func testANarrowScreenKeepsTheFullHeight() throws {
        XCTAssertEqual(
            try makePayload().visible(inPreviewAspect: 0.5).displayImage.size, CGSize(width: 96, height: 192))
    }

    func testAPhotoStoredSidewaysIsCutAsItLooks() throws {
        let stored = UIGraphicsImageRenderer(size: CGSize(width: 192, height: 108), format: .one).image { _ in }
        let photo = UIImage(cgImage: try XCTUnwrap(stored.cgImage), scale: 1, orientation: .right)
        XCTAssertEqual(photo.size, photoSize)
        let visible = RecognitionImagePayload.cameraCapture(image: photo, data: Data([1])).visible(inPreviewAspect: 1.2)
        XCTAssertEqual(visible.displayImage.size, CGSize(width: 108, height: 90))
        XCTAssertEqual(UIImage(data: visible.uploadData)?.size, CGSize(width: 108, height: 90))
    }

    func testAPhotoThatIsFullyVisibleKeepsItsOriginalBytes() throws {
        let payload = try makePayload()
        XCTAssertEqual(payload.visible(inPreviewAspect: 108.0 / 192).uploadData, payload.uploadData)
    }

    func testTableSearchesOnlyWhatThePreviewShows() async throws {
        let payload = try makePayload()
        let searched = SearchedSizes()
        let scan = AutoScanViewModel(
            detectorProvider: { nil }, recognitionQueue: RecognitionQueue(recognize: { _, _, _, _ in .sample }),
            cropImage: { image, _ in
                await searched.add(image.size)
                return CardCropResult(crops: [], detectedCount: 0)
            }
        )
        scan.captureFocusedPhoto = { _ in .success(payload) }
        let controller = CameraViewController(startSession: { $0() })
        controller.loadViewIfNeeded()
        // The unfolded screen, wider than tall, while the camera picture stays tall.
        controller.view.frame = CGRect(x: 0, y: 0, width: 960, height: 800)
        let coordinator = CameraCaptureCoordinator()
        coordinator.controller = controller
        scan.captureCoordinator = coordinator

        let problem = await scan.captureTablePhoto(cropEnabled: true)

        XCTAssertNil(problem)
        let sizes = await searched.sizes
        XCTAssertEqual(sizes, [CGSize(width: 108, height: 90)])
        controller.shutDown()
    }

#if DEBUG
    func testRunLogSaysHowATrimmedPhotoWasTaken() async throws {
        let picture = try XCTUnwrap(try makePayload().displayImage.cgImage)
        let file = NSMutableData()
        let writer = try XCTUnwrap(CGImageDestinationCreateWithData(file, "public.jpeg" as CFString, 1, nil))
        let exif: [CFString: Any] = [
            kCGImagePropertyExifFocalLenIn35mmFilm: 28, kCGImagePropertyExifISOSpeedRatings: [1000]
        ]
        CGImageDestinationAddImage(writer, picture, [kCGImagePropertyExifDictionary: exif] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(writer))
        let payload = RecognitionImagePayload.cameraCapture(image: UIImage(cgImage: picture), data: file as Data)
        let name = "trimmed-photo-tests-\(UUID())"
        let model = AppModel(preferences: try XCTUnwrap(UserDefaults(suiteName: name)))
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        model.debugOfflineStationRecognition = true
        let scan = AutoScanViewModel(
            detectorProvider: { nil }, recognitionQueue: RecognitionQueue(recognize: { _, _, _, _ in .sample }),
            cropImage: { _, _ in CardCropResult(crops: [], detectedCount: 0) }
        )
        scan.appModel = model
        let before = try loggedPhotos()

        await scan.enqueueCapturedImage(
            payload.visible(inPreviewAspect: 1.2), cropEnabled: true, cameraPhoto: payload.uploadData)

        let new = try XCTUnwrap(try loggedPhotos().subtracting(before).first)
        defer { try? FileManager.default.removeItem(at: new) }
        let entry = try JSONSerialization.jsonObject(with: Data(contentsOf: new)) as? [String: Any]
        let camera = try XCTUnwrap(entry?["camera"] as? [String: Any])
        XCTAssertEqual(camera["iso"] as? Int, 1000)
        XCTAssertEqual(camera["focalLengthIn35mm"] as? Int, 28)
        XCTAssertEqual(entry?["height"] as? Int, 90)
    }

    private func loggedPhotos() throws -> Set<URL> {
        let folder = OfflineRunLog.standard.directory
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return Set((files ?? []).filter { $0.lastPathComponent.hasSuffix("-photo.json") })
    }
#endif

    /// Red where a wide screen hides the photo, green where it shows it.
    private func makePayload() throws -> RecognitionImagePayload {
        let image = UIGraphicsImageRenderer(size: photoSize, format: .one).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(origin: .zero, size: photoSize))
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 51, width: 108, height: 90))
        }
        return try XCTUnwrap(RecognitionImagePayload.generatedJPEG(from: image))
    }

    private enum Color { case red, green, mixed }

    /// Checks the top and bottom rows, where a wrong cut would show red.
    private func color(of image: UIImage) throws -> Color {
        let source = try XCTUnwrap(image.cgImage)
        var pixels = [UInt8](repeating: 0, count: source.width * source.height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels, width: source.width, height: source.height, bitsPerComponent: 8,
            bytesPerRow: source.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        let rows = [2, source.height - 3].map { row in
            let start = (row * source.width + source.width / 2) * 4
            return pixels[start] > pixels[start + 1] ? Color.red : .green
        }
        return rows[0] == rows[1] ? rows[0] : .mixed
    }
}

private actor SearchedSizes {
    private(set) var sizes = [CGSize]()
    func add(_ size: CGSize) { sizes.append(size) }
}

private extension UIGraphicsImageRendererFormat {
    static var one: UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return format
    }
}
