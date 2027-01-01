import CoreGraphics

/// Recognizes the back of a Magic card, which often shows on the facing page of an open binder.
///
/// Every back has the same design, so its coarse colors match a small reference. Whole backs
/// match at about 0.9, while none of about 7,800 saved pictures of card fronts passed 0.73, either way up.
enum CardBackCheck {
    static let columns = 8
    static let rows = 11
    private static let blockSide = 16
    private static let minimumMatch = 0.8
    /// A back cut off by the photo's edge matches less well. Fronts must still not pass.
    private static let minimumPartialMatch = 0.75

    static func isCardBack(_ image: CGImage, isWhole: Bool = true) -> Bool {
        guard let match = match(image) else { return false }
        return match >= (isWhole ? minimumMatch : minimumPartialMatch)
    }

    /// Correlation with the reference, ignoring overall brightness and tint. Nil for a plain picture.
    /// Backs may lie upside down, since crops are only turned upright by their text, so both ways up count.
    static func match(_ image: CGImage) -> Double? {
        guard let pixels = coarseColors(of: image),
              let found = normalized(pixels), let reference = normalized(referenceColors) else { return nil }
        let upsideDown = stride(from: found.count - 3, through: 0, by: -3).flatMap { found[$0..<$0 + 3] }
        return max(correlation(found, reference), correlation(upsideDown, reference))
    }

    private static func correlation(_ first: [Double], _ second: [Double]) -> Double {
        zip(first, second).reduce(0) { $0 + $1.0 * $1.1 }
    }

    /// Averages blocks of pixels. Scaling straight down to 8 by 11 skips most of the picture.
    private static func coarseColors(of image: CGImage) -> [Double]? {
        let width = columns * blockSide, height = rows * blockSide
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var sums = [Double](repeating: 0, count: columns * rows * 3)
        for y in 0..<height {
            for x in 0..<width {
                let block = (y / blockSide * columns + x / blockSide) * 3
                for channel in 0..<3 { sums[block + channel] += Double(bytes[(y * width + x) * 4 + channel]) }
            }
        }
        return sums.map { $0 / Double(blockSide * blockSide) }
    }

    private static func normalized(_ colors: [Double]) -> [Double]? {
        var means = [0.0, 0.0, 0.0]
        for (index, value) in colors.enumerated() { means[index % 3] += value * 3 / Double(colors.count) }
        let centered = colors.enumerated().map { $0.element - means[$0.offset % 3] }
        let length = centered.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return length > 1 ? centered.map { $0 / length } : nil
    }

    /// Red, green and blue of an 8 by 11 thumbnail, averaged from two photographed backs.
    static let referenceColors: [Double] = [
        50, 46, 41, 56, 51, 46, 60, 54, 48, 64, 58, 51, 74, 66, 54, 83, 74, 56, 86, 76, 56, 81, 78, 65,
        71, 50, 36, 72, 54, 41, 115, 80, 59, 136, 90, 64, 132, 93, 69, 111, 88, 60, 126, 97, 56, 92, 82, 61,
        66, 52, 41, 103, 82, 72, 118, 87, 72, 120, 91, 76, 124, 91, 76, 119, 96, 86, 110, 91, 66, 90, 78, 60,
        82, 64, 54, 114, 94, 84, 103, 88, 79, 130, 94, 75, 132, 94, 76, 138, 100, 81, 122, 96, 77, 86, 76, 60,
        106, 70, 54, 141, 86, 54, 146, 90, 58, 150, 94, 62, 152, 96, 64, 156, 100, 68, 140, 98, 74, 82, 74, 60,
        115, 74, 57, 142, 86, 54, 144, 92, 58, 150, 98, 66, 145, 94, 65, 155, 98, 66, 141, 96, 74, 76, 69, 58,
        110, 70, 52, 140, 84, 52, 145, 90, 56, 146, 91, 59, 142, 92, 63, 153, 96, 64, 136, 95, 72, 74, 68, 59,
        90, 59, 46, 138, 83, 52, 144, 88, 57, 145, 89, 56, 148, 92, 60, 154, 97, 65, 114, 82, 66, 76, 70, 58,
        58, 42, 34, 124, 84, 62, 138, 92, 65, 140, 94, 67, 142, 96, 68, 140, 97, 74, 93, 70, 54, 78, 70, 58,
        56, 38, 30, 71, 64, 62, 100, 90, 84, 116, 100, 90, 106, 96, 88, 94, 87, 79, 99, 72, 52, 83, 71, 59,
        42, 32, 26, 42, 34, 30, 46, 40, 35, 56, 47, 42, 62, 53, 46, 66, 56, 47, 68, 58, 49, 76, 70, 60
    ]
}
