import CoreGraphics
import Foundation
import ImageIO
#if canImport(SharedJPEG)
  import SharedJPEG
#endif

  struct OfflinePixels {
    let rgba: [UInt8]
    let width: Int
    let height: Int

    static func decode(_ data: Data) throws -> OfflinePixels {
      guard !data.isEmpty, data.count <= 32 * 1024 * 1024 else { throw OfflineError.invalidImage }
      #if canImport(SharedJPEG)
      var pointer: UnsafeMutablePointer<UInt8>?
      var width: Int32 = 0
      var height: Int32 = 0
      let status = data.withUnsafeBytes {
        shared_jpeg_decode(
          $0.bindMemory(to: UInt8.self).baseAddress, data.count, &pointer, &width, &height)
      }
      guard status == 0, let pointer else { throw OfflineError.invalidImage }
      defer { shared_jpeg_free(pointer) }
      let pixels = OfflinePixels(
        rgba: Array(UnsafeBufferPointer(start: pointer, count: Int(width) * Int(height) * 4)),
        width: Int(width), height: Int(height)
      )
      return pixels.oriented(orientation(data))
      #elseif DEBUG
        throw OfflineError.missingAssets
      #else
        #error("The JPEG decoder is missing. Run scripts/stage-offline-recognition.py first.")
      #endif
    }

    private static func orientation(_ data: Data) -> Int {
      guard let source = CGImageSourceCreateWithData(data as CFData, nil),
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let orientation = properties[kCGImagePropertyOrientation] as? Int,
        (1...8).contains(orientation)
      else { return 1 }
      return orientation
    }

    /// An orientation of 6 stands for a picture that must turn a quarter clockwise.
    func turnedClockwise() -> OfflinePixels { oriented(6) }

    func turnedOver() -> OfflinePixels { oriented(3) }

    private func oriented(_ orientation: Int) -> OfflinePixels {
      guard orientation != 1 else { return self }
      let outputWidth = orientation >= 5 ? height : width
      let outputHeight = orientation >= 5 ? width : height
      var output = [UInt8](repeating: 0, count: outputWidth * outputHeight * 4)
      for y in 0..<outputHeight {
        for x in 0..<outputWidth {
          let source = sourceCoordinate(x: x, y: y, orientation: orientation)
          for channel in 0..<4 {
            output[(y * outputWidth + x) * 4 + channel] =
              rgba[(source.1 * width + source.0) * 4 + channel]
          }
        }
      }
      return OfflinePixels(rgba: output, width: outputWidth, height: outputHeight)
    }

    private func sourceCoordinate(x: Int, y: Int, orientation: Int) -> (Int, Int) {
      switch orientation {
      case 2: (width - 1 - x, y)
      case 3: (width - 1 - x, height - 1 - y)
      case 4: (x, height - 1 - y)
      case 5: (y, x)
      case 6: (y, height - 1 - x)
      case 7: (width - 1 - y, height - 1 - x)
      case 8: (width - 1 - y, x)
      default: (x, y)
      }
    }

    func tensor() -> [Float] {
      let rgb = OfflineResize.resize(self, width: 224, height: 224)
      let mean: [Float] = [0.48145466, 0.4578275, 0.40821073]
      let deviation: [Float] = [0.26862954, 0.26130258, 0.27577711]
      return (0..<3).flatMap { channel in
        (0..<(224 * 224)).map { pixel in
          (Float(rgb[pixel * 3 + channel]) / 255 - mean[channel]) / deviation[channel]
        }
      }
    }

    func optionalOCRCrop(_ rectangle: [Double]) throws -> (OfflinePixels, [Double])? {
      do {
        return try crop(rectangle)
      } catch OfflineError.roiTooLarge {
        // Optional evidence must not discard an otherwise usable image best guess.
        return nil
      }
    }

    /// Left, top, right and bottom pixel positions for the same edges given as fractions.
    private func pixelEdges(_ rectangle: [Double]) throws -> [Int] {
      guard rectangle.count == 4, rectangle.allSatisfy({ $0.isFinite && (0...1).contains($0) }),
        rectangle[0] < rectangle[2], rectangle[1] < rectangle[3], width > 0, height > 0
      else { throw OfflineError.invalidImage }
      let edges = rectangle.enumerated().map { index, value in
        Int((value * Double(index.isMultiple(of: 2) ? width : height)).rounded(.toNearestOrEven))
      }
      guard edges[2] > edges[0], edges[3] > edges[1] else { throw OfflineError.invalidImage }
      return edges
    }

    private func copy(_ edges: [Int]) -> OfflinePixels {
      let copyWidth = edges[2] - edges[0]
      let copyHeight = edges[3] - edges[1]
      var output = [UInt8]()
      output.reserveCapacity(copyWidth * copyHeight * 4)
      for y in edges[1]..<edges[3] {
        output += rgba[((y * width + edges[0]) * 4)..<((y * width + edges[2]) * 4)]
      }
      return OfflinePixels(rgba: output, width: copyWidth, height: copyHeight)
    }

    func region(_ rectangle: [Double]) throws -> OfflinePixels {
      copy(try pixelEdges(rectangle))
    }

    /// A region enlarged three times for text recognition, with its exact edges as fractions.
    func crop(_ rectangle: [Double]) throws -> (OfflinePixels, [Double]) {
      let edges = try pixelEdges(rectangle)
      let outputWidth = (edges[2] - edges[0]) * 3
      let outputHeight = (edges[3] - edges[1]) * 3
      guard outputWidth * outputHeight <= 4_000_000 else { throw OfflineError.roiTooLarge }
      let rgb = OfflineResize.resize(copy(edges), width: outputWidth, height: outputHeight)
      let rgba = stride(from: 0, to: rgb.count, by: 3).flatMap { index -> [UInt8] in
        [rgb[index], rgb[index + 1], rgb[index + 2], 255]
      }
      let actual = edges.enumerated().map {
        Double($0.element) / Double($0.offset.isMultiple(of: 2) ? width : height)
      }
      return (OfflinePixels(rgba: rgba, width: outputWidth, height: outputHeight), actual)
    }

    func image() throws -> CGImage {
      guard let provider = CGDataProvider(data: Data(rgba) as CFData),
        let space = CGColorSpace(name: CGColorSpace.sRGB),
        let image = CGImage(
          width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
          bytesPerRow: width * 4, space: space,
          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
      else { throw OfflineError.invalidImage }
      return image
    }
  }
