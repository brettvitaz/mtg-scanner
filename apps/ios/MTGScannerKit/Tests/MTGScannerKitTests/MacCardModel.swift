import CoreGraphics
import Foundation
@testable import MTGScannerKit

/// Asks `scripts/card-model-server` for card boxes. It runs the app's detector on the Mac, where the model can use
/// the Neural Engine as on an iPhone. The simulator can only use the processor, which takes about nine times longer.
final class MacCardModel: @unchecked Sendable {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    private let connection: Int32
    private let lock = NSLock()

    /// Nil when no server was started for this run; the model then runs in the simulator.
    static func ifRunning() throws -> MacCardModel? {
        try ProcessInfo.processInfo.environment["CARD_MODEL_SOCKET"].map(MacCardModel.init(path:))
    }

    private init(path: String) throws {
        connection = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw Failure(description: "The socket path is too long")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let status = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(connection, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard status == 0 else { throw Failure(description: "No card model server at \(path)") }
    }

    deinit { close(connection) }

    /// A lost server must not pass for a picture without cards, so it stops the test run.
    func detect(in picture: CGImage) -> [CardBoundingBox] {
        lock.lock()
        defer { lock.unlock() }
        do {
            try send(picture)
            return try receiveBoxes().filter { $0.confidence >= CardCropService.modelConfidence }
        } catch {
            fatalError("The card model server stopped answering: \(error)")
        }
    }

    private func send(_ picture: CGImage) throws {
        let (width, height) = (picture.width, picture.height)
        guard let colors = Self.sendableColors(of: picture),
              let profile = colors.copyICCData() as Data?,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: colors,
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ), let pixels = context.data
        else { throw Failure(description: "Could not copy the picture") }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        try [width, height, profile.count].map(UInt32.init).withUnsafeBytes(sendAll)
        try profile.withUnsafeBytes(sendAll)
        try sendAll(UnsafeRawBufferPointer(start: pixels, count: width * height * 4))
    }

    /// Drawn pictures use the extended range, which has no 8-bit form, and device colors have no profile to send.
    /// Standard sRGB holds the same colors as both.
    private static func sendableColors(of picture: CGImage) -> CGColorSpace? {
        guard let own = picture.colorSpace, own.model == .rgb, !CGColorSpaceUsesExtendedRange(own),
              own.copyICCData() != nil else { return CGColorSpace(name: CGColorSpace.sRGB) }
        return own
    }

    private func sendAll(_ bytes: UnsafeRawBufferPointer) throws {
        var rest = bytes[...]
        while !rest.isEmpty {
            let sent = Darwin.send(connection, UnsafeRawBufferPointer(rebasing: rest).baseAddress, rest.count, 0)
            guard sent > 0 else { throw Failure(description: "Could not send") }
            rest = rest.dropFirst(sent)
        }
    }

    private func receiveBoxes() throws -> [CardBoundingBox] {
        let count = try receive(MemoryLayout<UInt32>.size).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        return try (0..<count).map { _ in
            let values = try receive(5 * MemoryLayout<Double>.size).withUnsafeBytes { bytes in
                (0..<5).map { bytes.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Double>.size, as: Double.self) }
            }
            return CardBoundingBox(
                rect: CGRect(x: values[0], y: values[1], width: values[2], height: values[3]),
                confidence: Float(values[4])
            )
        }
    }

    private func receive(_ count: Int) throws -> Data {
        var data = Data(count: count)
        try data.withUnsafeMutableBytes { buffer in
            var rest = buffer[...]
            while !rest.isEmpty {
                let start = UnsafeMutableRawBufferPointer(rebasing: rest).baseAddress
                let received = recv(connection, start, rest.count, 0)
                guard received > 0 else { throw Failure(description: "The connection closed") }
                rest = rest.dropFirst(received)
            }
        }
        return data
    }
}
