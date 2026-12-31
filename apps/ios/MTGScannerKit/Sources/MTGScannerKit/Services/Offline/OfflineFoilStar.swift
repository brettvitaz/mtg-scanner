#if DEBUG
  import Accelerate
  import Foundation

  /// Finds the shooting star printed at the lower left of the text box on foils from 1999 to 2003.
  /// Often nothing else tells such a foil from the ordinary card.
  enum OfflineFoilStar {
    /// Real stars scored 0.53 or more on station scans, and ordinary cards 0.49 or less.
    static let seen = 0.51
    /// Below this the corner shows no star. In between, the picture doesn't settle it.
    static let absent = 0.42

    static let side = 54
    private static let cardSize = (width: 729.0, height: 1020.0)
    /// Where the star's center can be, relative to the card.
    private static let columns = 0.16...0.24
    private static let rows = 0.84...0.91
    private static let blurRadius = 11

    /// The best match from 0 to 1, or nil for a sideways crop.
    static func score(_ card: OfflinePixels) throws -> Double? {
      guard card.width <= card.height else { return nil }
      let margin = Double(side / 2 + blurRadius)
      let left = columns.lowerBound - margin / cardSize.width, right = columns.upperBound + margin / cardSize.width
      let top = rows.lowerBound - margin / cardSize.height, bottom = rows.upperBound + margin / cardSize.height
      let region = try card.region([left, top, right, bottom])
      let width = Int(((right - left) * cardSize.width).rounded())
      let height = Int(((bottom - top) * cardSize.height).rounded())
      let rgb = OfflineResize.resize(region, width: width, height: height)
      let gray = stride(from: 0, to: rgb.count, by: 3).map {
        0.299 * Float(rgb[$0]) + 0.587 * Float(rgb[$0 + 1]) + 0.114 * Float(rgb[$0 + 2])
      }
      let detail = removingShading(gray, width: width, height: height)
      return bestMatch(template.map(Float.init), in: detail, width: width - 2 * blurRadius)
    }

    /// Subtracts the local average, so only fine lines such as the star's rays are left.
    private static func removingShading(_ gray: [Float], width: Int, height: Int) -> [Float] {
      let span = 2 * blurRadius + 1
      let average = vDSP.convolve(
        gray, rowCount: height, columnCount: width,
        withKernel: [Float](repeating: 1 / Float(span * span), count: span * span),
        kernelRowCount: span, kernelColumnCount: span)
      return (blurRadius..<height - blurRadius).flatMap { row in
        (blurRadius..<width - blurRadius).map { gray[row * width + $0] - average[row * width + $0] }
      }
    }

    private static func bestMatch(_ template: [Float], in detail: [Float], width: Int) -> Double {
      let pattern = vDSP.add(-vDSP.mean(template), template)
      let patternEnergy = vDSP.sumOfSquares(pattern)
      let height = detail.count / width
      var best: Float = 0
      for top in 0...height - side {
        for left in 0...width - side {
          let window = (0..<side).flatMap { row -> ArraySlice<Float> in
            let start = (top + row) * width + left
            return detail[start..<start + side]
          }
          let sum = vDSP.sum(window)
          let energy = max(vDSP.sumOfSquares(window) - sum * sum / Float(window.count), Float(window.count))
          best = max(best, vDSP.dot(window, pattern) / (energy * patternEnergy).squareRoot())
        }
      }
      return Double(best)
    }

    /// The average of real stars after the same shading removal, as 54 by 54 gray values.
    static let template = [UInt8](Data(base64Encoded: encodedTemplate) ?? Data())
    private static let encodedTemplate = """
      e3x6enh1dnd2dnRydHd4d3NwbW1wbWhrdomeoY92amlrb3NzcXR5eHd5fXx3dHN0dXh7f4F9en19e3lzdHZ0dHVycnN1cm5tbm1sbGpqdIqf\
      o5F3aWdpbG9ycnV5d3N1ent5dnFxc3Z7gIF6dnt+f3tzcnV0cnRzcXJ0cWtra25sbmxpc4yiqJZ4ampra2ttcXR2dXJ1d3d2cm1vdHuAf3ly\
      dHd9hIN6dnNxcHFycnN2cWxqam5xcWxoc42jqJd5bGxsa2trbnR2dXNzc3Nva2t0fYeGenBqcXJ4f4aGgHZuam1zc3RzbmtqbXBycmtnc42g\
      pZV5a2xta25vbnF1dnRwbm1qZ2+AiIqCdGxocnBzeIGJiX1xaGtwcXNvbWxsbW9vbmhmdI2gppZ4aGlsbXBxbWxwcnFuaWhpb3qJi4Fzamhm\
      dHNydHiCiomBdWxrbnFwbm5tbG5saWdpdo+jqZd5Z2Vqbm9uaWlpa2tpZWRufomLgG9mZGNid3d0dHR4go6QhXZubHFycG5tbm5rZWVpeJGj\
      ppZ7Z2FlaGppZWRmZmRlZGl9kJCEcGNiYl5fd3V1dHJzeIeVk4d7cW1vbmxsb3BtZ2RpeJGio5R5ZmFkZmZlY2JjYl5ha3iPmY15Zl5eYFxb\
      dXJyc3FxcXqNmJSLfXFsamtqbW9va2Vmd46fo5R2Z2VlZ2VkYmFgX2BoeIWQkH1rX1hXWFZVdXRycG9xb3F+j5eXkIJxaGdmaGpramVmdY2f\
      ppR0ZmVlZWRiX1tZXWp7jI+DdGReWVJRUlNXd3d2c3N1cnB3hJCZmpKBcWZjY2Roa2hmdo6hqZl0Yl9jY19eXFdXYniNl45yXFJUVlNUWmJs\
      eHd4eHh5d3R3e4KOl5mRgXJmYWFpamdnd4+eqJx4XllcXFlZWFtpeo2YjnVcUk9SWV5ndICLd3Z4eXp6enl3dHeCjZaXjX9yZ2JmZ2NkdpCd\
      o5h2WlRUVldYXGyGmJ2UeFtPV11ia3aBjJaceHd5e3t8fXt2cnR5gYyXlo+FdWdkYl5gdZOdnpBwV1FSU1dfa4GZn453YVlea3qBhY2SlpeY\
      d3h6enh7fXl0cXBwdoGPmJiRhHNnXlpcco+Yl4lpVFNUWGBtfIualn1jYG59h4qNkZiXlI6QdHR2dHJ1d3JwbWtpbnWCkJSSjoRzYVdYbIqW\
      lYdlTlBYZneCiIqNjn5vdoOPlo6HipKTkImKb3Fybmxub25samZjY2dxgIyQkpCCbFpXaIeWlohlS1Fhc4aNiYKDiISDiIuUmY+EhYmNkY+M\
      b29wb21ub25raWVkY2Roc4SNj5CKfWheaoOQkYdqVl1ueoWJhYOKjomJjY2TmZKGhIeNl5mWdHN1dXR0c3BubGtqaWdkZnSCio2Mh3pxeIKF\
      hYJ0bHJ8gYOGi5KZmpCNjo6Ul5CJiYuPmZqafHp8fXp6end1cW9taGRfXWJufYmMi4aDiomEgYB+gIKDhIOFjpSXlpCPj4+RlJORk5SUmJaT\
      fH1/f3x7e3h1b2xnYl9cWFZZaX6KjIuLj42HgoKEhoaEg4KFi46OjpCSkpGSlZmWlJaUkYh+c3d5d3V0c29qZmNgYWBcWVRSXHCEi4yHhoWC\
      g4WFg4KCgoOHiouNkpaVkpOVnJ+Yj4l9d21hd3t8enp6eXdybGlqb25pZWRkZW9/jIyGhIB+hIaFhIODhIaNjIyPlJqXk5OXn6KdkoN1bGRd\
      lJecm5mZmZmWko+Qk5OOh4aFgYKJjoyIhYB+g4aGiIqIh4yTko+PlZqamJebo6mnopqQjImHtri9vbq4tra2trOzsbCspqKemZOSkY2KiIJ/\
      goWHi4+Ni5KZmJWVmqCioaGlqbGztbaztbm7ycrLzMrJxsTExL+9vLm1sKymoZuZlZGRjoeBgYSIjZKSkpibnZ2gp6yvrq+xs7i+wsTBwMbL\
      xMjJyMfGxcPExsK/vr26tLCrpqKfmZWUko2Hg4SIjZKXmJico6mvtbi3tre3t7i5vL66t7m8o6eppqWmpqmsr6unp6mppaKdlpWZmpWVlpGN\
      i4qLjZKYk4iFjpqjqKikoaCempaWmpybl5WUdHV1cG5sa2xscG5qam1sZmFeW2qJmZmZmpeTk5KSlJiah2BDRVFaZGVfW15hYF1cYmNkZGFf\
      SEZGRT85Ozs3NDExNDQtHxYSH02Enp+am5qZmpqcnaOljlQcCg8UHiEeHycuMzQzNTc4Ojk3Ojk5OjUwMzQyLCUjKywhDwYJLG2erKqjnZ+h\
      oqSko6mxp3g1CgAGEBYWGiImKSoqKywsLzEwQ0JDQj89Pj9AOjAsMDIoGRoyaKG4vK6cmaKnqKqhm6e3uqZyMhASICsyNjk3MzM4ODc4OzxA\
      TU1PTUpISElIRD04My4qK0ZwoL/Fv514gaGtsauOe5S2wb6qdTogJzZAREVDQEFFRUBCR0pOTlJWVFBKSkxLS0hANi0vS4Gov8nBpG9Qb6O3\
      u6t1UmucusTEr3g+KjI8PT5CRklOTEdLUU9RSk9WVlNOTExNTk5FOTVPg7fIy8GdZTY1bKvBxrJnLzdom7vKyrJ+RzM0NDU+Rk1PTk9RU1JQ\
      S0xQUlFOTU1PT05GPk+Iu9XSwZpdKxkucLLIz7tnIBg3Zpe9z9K3fEUzNDpBSE9QUFNUVVVUUk1OT09NTE1PT0pIVIPA2de9i1InFhUqcrbN\
      1cJtJBMdMlmTwdnYt3tKOkJKTVBQT1VZWVhbWFRVVFRST1BSTktehrnh4L6FRyMcHhsrc7vS2sNuKh0fIStZmMjf379+TEVRWFhVVVtfXl1j\
      X15hYWFeWllZVWSUxuLnx4dNLCEkJiEudsDY3cNuLCYtLSgyXpnJ6ea9gFxbZGlpZmNlZmZqZ2hqampraGVgaI/H6evLkVU6MzAwLCQvdsXc\
      4MRuMC06PTkxOWGe1u/owIlnZnN5dW1sbXBzb29ycW5tamlvkMDj5siWZUhBQDs5Mykydsfh5cRvNDRESUQ6NUFsptXt5LyGaG55d3NycnV7\
      cXJ1cW1pZG2LvODhvYhiVlJPS0ZCOi81esnk6MdzOjhHTkpBPUJRc6LQ5t+2f2Nob29wb3J8bm9wbWpnbIm01te2hGBZXlxYU0xGPzM5fMrn\
      6sh2Pj1JTkxJS05UX3qkyN/UpXBbYWlsbHF4a2dnZmNng7DR0K2BZV9kbGhfVUtEPTY/f8nq8cl2RENPU09PUlljaG19m8LUwphtXWJmZ2ty\
      cGdlZGd9psnIqH5nZGdqa2ZaTkZDPzlHhM3x9815S0tYXFNQVFtncW5qeJq6zsSbcmFhZGlyeXBpaXqfwMKkfmZma2xsaF1RSEJFRkFPidD1\
      +Mx5TlFbXFNPVltibXFub3yUuc/BmHRkZm51fXVtdpOztp6CbmdrcXNvaF5STUpLTEhVic/298VxS1FaWFBQWV9ibHR0cHB5krDDtZNxZWx0\
      f3Z3iqOnjnJrb3Fzc3NxaWBXVFZXUE1ajNH6+r5oR01XVVFUXmRobXBxb3BydomouKuHaWZwgn6Hmp2Ia11jcXd5d3Vya2JbWmBfVU9cj9f+\
      +rliQklRT1BYYmdsbGpqbXBuanKHo7Cff2hoho6YmYluX15kbnN4endwaWFaWV5fVk9WjNb/+rdgQ0pNTVBZYGdvcGxqaWtqaWtwf5ejlnhq\
      i5aZjXllYGJlbG9zeHZwaGBZWFpcWFBShND9+bNeRk5RUlRYXmVvdG9rampsbnBqanmOmo53j5KNf3BlYmRmamxuc3VxaF5ZWVlaWFBQfsj5\
      965aR1JVWVpaXGNudHFtbW9vcnVtZ2t1ipOEjIqDeXBraGRjZWtwdXhzaVxaXFtbWFBNesb386tbSlRaX2FcW2FtdHRvbnBydHRrY2NmcoGE
      """
  }
#endif
