// Swift adaptation of Pillow 12.2.0 Resample.c; original fixed-point bicubic arithmetic preserved.
/*
The Python Imaging Library (PIL) is

    Copyright © 1997-2011 by Secret Labs AB
    Copyright © 1995-2011 by Fredrik Lundh and contributors

Pillow is the friendly PIL fork. It is

    Copyright © 2010 by Jeffrey 'Alex' Clark and contributors

Like PIL, Pillow is licensed under the open source MIT-CMU License:

By obtaining, using, and/or copying this software and/or its associated
documentation, you agree that you have read, understood, and will comply
with the following terms and conditions:

Permission to use, copy, modify and distribute this software and its
documentation for any purpose and without fee is hereby granted,
provided that the above copyright notice appears in all copies, and that
both that copyright notice and this permission notice appear in supporting
documentation, and that the name of Secret Labs AB or the author not be
used in advertising or publicity pertaining to distribution of the software
without specific, written prior permission.

SECRET LABS AB AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS
SOFTWARE, INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS.
IN NO EVENT SHALL SECRET LABS AB OR THE AUTHOR BE LIABLE FOR ANY SPECIAL,
INDIRECT OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM
LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE
OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR
PERFORMANCE OF THIS SOFTWARE.
*/
#if DEBUG
  import Foundation

  // Fixed-point Pillow-compatible bicubic kernel from the audited shared preprocessing bridge.
  enum OfflineResize {
    private struct Tap {
      let first: Int
      let weights: [Int64]
    }

    private static func cubic(_ value: Double) -> Double {
      let value = abs(value)
      if value < 1 { return (1.5 * value - 2.5) * value * value + 1 }
      if value < 2 { return (((value - 5) * value + 8) * value - 4) * -0.5 }
      return 0
    }

    private static func taps(_ input: Int, _ output: Int) -> [Tap] {
      let scale = Double(input) / Double(output)
      let filterScale = max(1, scale)
      return (0..<output).map { index in
        let center = (Double(index) + 0.5) * scale
        let first = max(0, Int(center - 2 * filterScale + 0.5))
        let last = min(input, Int(center + 2 * filterScale + 0.5))
        let weights = (first..<last).map {
          cubic((Double($0) - center + 0.5) * (1.0 / filterScale))
        }
        let total = weights.reduce(0, +)
        return Tap(
          first: first,
          weights: weights.map {
            let normalized = total == 0 ? $0 : $0 / total
            return Int64(normalized * 4_194_304 + (normalized < 0 ? -0.5 : 0.5))
          })
      }
    }

    private static func sample(_ tap: Tap, pixel: (Int) -> UInt8) -> UInt8 {
      var sum: Int64 = 2_097_152
      for index in tap.weights.indices {
        sum += Int64(pixel(tap.first + index)) * tap.weights[index]
      }
      return UInt8(max(0, min(255, sum >> 22)))
    }

    static func resize(_ image: OfflinePixels, width: Int, height: Int) -> [UInt8] {
      let horizontal = horizontal(image, width: width)
      if height == image.height { return horizontal }
      let verticalTaps = taps(image.height, height)
      var result = [UInt8](repeating: 0, count: width * height * 3)
      for y in 0..<height {
        for x in 0..<width {
          for channel in 0..<3 {
            result[(y * width + x) * 3 + channel] = sample(verticalTaps[y]) {
              horizontal[($0 * width + x) * 3 + channel]
            }
          }
        }
      }
      return result
    }

    private static func horizontal(_ image: OfflinePixels, width: Int) -> [UInt8] {
      let horizontalTaps = taps(image.width, width)
      var result = [UInt8](repeating: 0, count: width * image.height * 3)
      for y in 0..<image.height {
        for x in 0..<width {
          for channel in 0..<3 {
            let value =
              width == image.width
              ? image.rgba[(y * width + x) * 4 + channel]
              : sample(horizontalTaps[x]) { image.rgba[(y * image.width + $0) * 4 + channel] }
            result[(y * width + x) * 3 + channel] = value
          }
        }
      }
      return result
    }
  }
#endif
