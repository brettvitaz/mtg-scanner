import CoreVideo
import UIKit
import XCTest
@testable import MTGScannerKit

/// Camera frames for tests of the live preview, 1920 by 1080 pixels as the sensor sees them.
enum LiveFrame {
    static let size = CGSize(width: 1920, height: 1080)

    /// The saved binder page on a plain table, as the camera sees it when the phone is held upright.
    static func binderPage() throws -> CGImage {
        let samples = (0..<6).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
            .appendingPathComponent("samples/test/binder_page_1.jpg")
        let photo = try XCTUnwrap(UIImage(contentsOfFile: samples.path))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let frame = UIGraphicsImageRenderer(size: size, format: format).image { context in
            // The sensor's picture is a quarter turn from the upright one.
            context.cgContext.translateBy(x: 0, y: size.height)
            context.cgContext.rotate(by: -.pi / 2)
            UIColor(white: 0.45, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: size.height, height: size.width))
            // Some way off, where the preview used to miss the cards.
            let scale = 0.7 * max(size.height / photo.size.width, size.width / photo.size.height)
            let shown = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
            photo.draw(in: CGRect(
                x: (size.height - shown.width) / 2, y: (size.width - shown.height) / 2,
                width: shown.width, height: shown.height))
        }
        return try XCTUnwrap(frame.cgImage)
    }

    static func make(showing cards: [CGRect]) throws -> CVPixelBuffer {
        try draw { context in
            context.setFillColor(UIColor(white: 0.1, alpha: 1).cgColor)
            for card in cards {
                // Core Graphics counts from the bottom, the cards from the top.
                context.fill(CGRect(
                    x: card.minX, y: size.height - card.maxY, width: card.width, height: card.height))
            }
        }
    }

    /// A dark shape with these corners, in pixels from the frame's bottom left.
    static func make(showingShape corners: [CGPoint]) throws -> CVPixelBuffer {
        try draw { context in
            context.setFillColor(UIColor(white: 0.1, alpha: 1).cgColor)
            context.addLines(between: corners)
            context.fillPath()
        }
    }

    static func make(showing picture: CGImage, shiftedBy shift: CGPoint) throws -> CVPixelBuffer {
        try draw { context in
            context.interpolationQuality = .high
            context.draw(picture, in: CGRect(origin: shift, size: size))
        }
    }

    private static func draw(_ content: (CGContext) -> Void) throws -> CVPixelBuffer {
        var created: CVPixelBuffer?
        let options = [kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, options, &created)
        let buffer = try XCTUnwrap(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let context = try XCTUnwrap(CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        context.setFillColor(UIColor(white: 0.85, alpha: 1).cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        content(context)
        return buffer
    }
}

/// Gives an engine one frame at a time and waits for its outlines.
final class FrameFeed {
    private let engine: CardDetectionEngine
    private var timestamp: TimeInterval = 0

    init(engine: CardDetectionEngine) { self.engine = engine }

    func outlines(of frame: CVPixelBuffer) throws -> [DetectedCard] {
        var outlines: [DetectedCard]?
        let done = XCTestExpectation(description: "outlines")
        engine.onDetection = {
            outlines = $0
            done.fulfill()
        }
        timestamp += 1.0 / 30
        engine.process(frame, timestamp: timestamp)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 10), .completed)
        // The outlines arrive just before the engine is free again, and it skips a frame that comes too early.
        // Asking for the mode waits for it.
        _ = engine.currentDetectionMode
        return try XCTUnwrap(outlines)
    }
}
