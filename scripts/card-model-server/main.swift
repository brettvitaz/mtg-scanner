// Runs the app's card detector on the Mac for tests in the iOS Simulator, which can use neither the Neural Engine nor
// the graphics chip and is about nine times slower. Compiled together with the app's own YOLOCardDetector.swift.
//
// Usage: card-model-server <model .mlpackage> <socket path>
//
// Request:  width, height, color profile length (UInt32 each), color profile, then BGRA pixels without row padding.
// Response: box count (UInt32), then x, y, width, height, confidence (Float64 each) for each box.
import CoreML
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("card-model-server: \(message)\n".utf8))
    exit(1)
}

func read(_ count: Int, from connection: Int32) -> Data? {
    var data = Data(count: count)
    let isComplete = data.withUnsafeMutableBytes { buffer -> Bool in
        var offset = 0
        while offset < count {
            let received = recv(connection, buffer.baseAddress! + offset, count - offset, 0)
            guard received > 0 else { return false }
            offset += received
        }
        return true
    }
    return isComplete ? data : nil
}

func readPicture(from connection: Int32) -> CGImage? {
    guard let header = read(12, from: connection) else { return nil }
    let sizes = header.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)).map(Int.init) }
    let (width, height) = (sizes[0], sizes[1])
    guard let profile = read(sizes[2], from: connection),
          let pixels = read(width * height * 4, from: connection),
          let colors = CGColorSpace(iccData: profile as CFData),
          let provider = CGDataProvider(data: pixels as CFData) else { return nil }
    return CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colors,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue).union(.byteOrder32Little),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
    )
}

func write(_ boxes: [CardBoundingBox], to connection: Int32) {
    var reply = withUnsafeBytes(of: UInt32(boxes.count)) { Data($0) }
    for box in boxes {
        let values = [box.rect.minX, box.rect.minY, box.rect.width, box.rect.height, CGFloat(box.confidence)]
        values.map(Double.init).withUnsafeBytes { reply.append(contentsOf: $0) }
    }
    // A reply is a few hundred bytes, which a socket takes whole.
    _ = reply.withUnsafeBytes { send(connection, $0.baseAddress, $0.count, 0) }
}

guard CommandLine.arguments.count == 3 else { fail("usage: card-model-server <model .mlpackage> <socket path>") }
let modelURL = try MLModel.compileModel(at: URL(fileURLWithPath: CommandLine.arguments[1]))
let path = CommandLine.arguments[2]
signal(SIGPIPE, SIG_IGN)

var address = sockaddr_un()
address.sun_family = sa_family_t(AF_UNIX)
guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { fail("the socket path is too long") }
withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
unlink(path)
let listener = socket(AF_UNIX, SOCK_STREAM, 0)
let isBound = withUnsafePointer(to: &address) { pointer in
    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
    }
}
guard isBound, listen(listener, 64) == 0 else { fail("could not listen on \(path)") }

while true {
    let connection = accept(listener, nil, nil)
    guard connection >= 0 else { continue }
    Thread.detachNewThread {
        defer { close(connection) }
        guard let detector = YOLOCardDetector(modelURL: modelURL) else { fail("could not load the model") }
        // The tests apply the app's threshold. Weaker boxes never push out stronger ones, so that gives the same result.
        detector.confidenceThreshold = 0.05
        while autoreleasepool(invoking: {
            guard let picture = readPicture(from: connection) else { return false }
            write(detector.detect(in: picture), to: connection)
            return true
        }) {}
    }
}
