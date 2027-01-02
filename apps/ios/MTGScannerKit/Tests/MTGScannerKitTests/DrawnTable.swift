import CoreGraphics

/// Finds the cards in pictures of `drawnTable`, for stand-ins of the card model.
enum DrawnTable {
    private static let side = 512
    /// The table's color.
    private static let table = (red: 150, blue: 130)

    /// The box in pixels around everything that isn't table, or nil when the cards fill less than
    /// `minimumFill` of it, because they don't stand straight.
    static func boxOfCards(in picture: CGImage, minimumFill: CGFloat) -> CGRect? {
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )?.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        var rows = [Int](repeating: 0, count: side), columns = rows
        for index in 0..<side * side
        where abs(Int(pixels[index * 4]) - table.red) > 12 || abs(Int(pixels[index * 4 + 2]) - table.blue) > 12 {
            rows[index / side] += 1
            columns[index % side] += 1
        }
        // A few pixels on a card look like the table, so a line counts from a tenth.
        func isFilled(_ count: Int) -> Bool { count > side / 10 }
        guard let top = rows.firstIndex(where: isFilled), let bottom = rows.lastIndex(where: isFilled),
              let left = columns.firstIndex(where: isFilled), let right = columns.lastIndex(where: isFilled)
        else { return nil }
        let box = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        // Cards that lean leave the corners of its box empty.
        guard CGFloat(rows.reduce(0, +)) > box.width * box.height * minimumFill else { return nil }
        return box.applying(CGAffineTransform(
            scaleX: CGFloat(picture.width) / CGFloat(side), y: CGFloat(picture.height) / CGFloat(side)
        ))
    }
}
