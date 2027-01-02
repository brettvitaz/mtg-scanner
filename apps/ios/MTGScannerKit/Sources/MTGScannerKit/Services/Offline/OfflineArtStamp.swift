import Foundation

  /// Finds the stamp that a promo carries at the lower right of its art: the date of the prerelease, or the
  /// planeswalker symbol of a promo pack. The rest of the card is the same as the ordinary printing.
  enum OfflineArtStamp {
    enum Reading: String, Codable {
      case prerelease, promoPack
      /// Something that may be a stamp, so the printing is open.
      case unclear
    }

    /// Where the date stands, from the top left.
    static let dateRegion = [0.42, 0.47, 0.96, 0.58]
    /// Of 440 ordinary scans and 900 published pictures, none scored more than 0.28. A real stamp scored 0.5.
    static let seen = 0.32
    /// Matches below this leave the printing unsure.
    static let clear = 0.4

    // MARK: - Date

    /// `year` is the year of the ordinary printing, and of its prerelease.
    static func date(in lines: [OfflineTextLine], year: Int) -> Reading? {
      // A card lying above this one can show its small print here.
      let texts = lines.map(\.text).filter { !$0.lowercased().contains(/wizards|coast|[©™&]/) }
      let numbers = texts.flatMap { $0.matches(of: /\d+/).compactMap { Int($0.output) } }
      let years = Set(numbers.filter((1990...2099).contains))
      if years == [year] || years.isEmpty && texts.contains(where: showsDays) { return .prerelease }
      // Foil can make the date hard to read. Art seldom shows this many digits.
      return texts.contains { $0.filter(\.isNumber).count >= 4 } ? .unclear : nil
    }

    /// The lines of the whole card that stand where the date does.
    static func dateLines(_ lines: [OfflineTextLine]) -> [OfflineTextLine] {
      lines.filter {
        let middle = 1 - ($0.y + $0.height / 2)
        return (dateRegion[1]...dateRegion[3]).contains(middle) && $0.x >= dateRegion[0] - 0.05
          && $0.x + $0.width >= 0.75
      }
    }

    /// Such as "21-22 April" before a misread year. The month is often misread too.
    private static func showsDays(_ text: String) -> Bool {
      guard let match = text.firstMatch(of: /(\d+)\s?[-–]\s?(\d+)\s+(\p{L}{3,})/),
        let first = Int(match.1), let last = Int(match.2), (1...31).contains(first), (1...31).contains(last)
      else { return false }
      let word = match.3.lowercased().unicodeScalars.map { $0.value }
      return months.contains { month in
        OfflineTitleIndex.distance(word, month, limit: month.count < 4 ? 0 : month.count / 3) != nil
      }
    }

    private static let months = [
      "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
      "december"
    ].map { $0.unicodeScalars.map(\.value) }

    // MARK: - Planeswalker symbol

    private static let cardSize = (width: 488, height: 680)
    private static let area = (left: 380, top: 277, width: 77, height: 95)
    private static let blurRadius = 10
    static let width = 39
    static let height = 57

    /// The best match from 0 to 1, or nil for a sideways crop.
    static func planeswalkerScore(_ card: OfflinePixels) throws -> Double? {
      guard card.width <= card.height else { return nil }
      let region = try card.region([
        Double(area.left) / Double(cardSize.width), Double(area.top) / Double(cardSize.height),
        Double(area.left + area.width) / Double(cardSize.width),
        Double(area.top + area.height) / Double(cardSize.height)
      ])
      let shapes = OfflineGrayImage(region, width: area.width, height: area.height).removingShading(radius: blurRadius)
      // The silver stamp reflects light or dark.
      return max(shapes.bestMatch(light), shapes.bestMatch(dark))
    }

    private static let light = OfflineGrayImage(values: template.map(Float.init), width: width, height: height)
    private static let dark = OfflineGrayImage(values: template.map { -Float($0) }, width: width, height: height)

    /// The average of 2,597 published stamps after the same steps, as 39 by 57 gray values.
    static let template = [UInt8](Data(base64Encoded: encodedTemplate) ?? Data())
    private static let encodedTemplate = """
      gIB/gICBgYGBf35+fX9+fXx9eoB9fX5+fX5+fn1/gICAf4CAgIGBgIB/f3+BgYGAf35+fH59fHx6fpKEe359fn19fX1/gH+Af39/f4GCgIB/fn+A\
      gICAfn19fH18e3x2f6SHd319fXx8fHt9gX+Af4B/f4GCgIB/fn5/f3+AfXx9fHx8ent0frGGdHx7e3t6e3t8gIB/f39/f4GCgIB+fX5/f39/fXt8\
      e3p7e3p0fbuIc3t6ent4ent8foB+f39+f4GCgIF+fX1/fn5+e3l5e3p5e3hye8GHcnp5eXh5dnh7fH59fn5+foGBgIB+fHx9fX19end3hn51eXdu\
      fciEb3d4dneGd3N5eXx7fHx8fYCAf358e3p8fHx7eHR2koJydXZrg9KDbXV3cXqafW93eHt6ent7e36Af357enp7fHp5dnFwqYJvc3NnhNmEa3Rz\
      b3Oxe251eXd5eXl5en9/fn16enp6e3l4dG5xr4RucnJlhduGaXFya3nDfmtzd3d4eXp5en5/fXx5eXh3eHd2c2t0t4Zpb29hiN2JZm5wZn/XgWdy\
      dXZ2dXd5eX1+fHp4d3R4dnV0cmd5wIlmbW1fjN+LY2xvY4Dff2Nyc3Z1dXR2d3t9e3p3dXOHenRzcWF9yItka2tdkOCOY2puYYXigGFxcXNziXh0\
      d3t9e3p3cnOfgW9xcF2F0IthZ2lZk96RYmdqXI7mhWFvcW9xq39wdnt7e3l4cHK1hWhvbFuR2IteY2VVmt2QYGNmV5bmimBqcGt0xIJrdXl6enh4\
      bXPEiGNuaVmY3IteYGFVpN6PXmBiUp3li15mbWd204NodHl4eXdzanfdjmBqZFWg2I1eXV1TtNaNY1lgT6rhj2Bia19+44dmcnd3d3VyZ3rikV1o\
      Y1ar0o9dVldUusyPYVNZTrHakWBfalyH5odkcXZ2dnJyY33lllxnW1S7ypZjVlZVwsCYaFJVU7zNlWJbZ1eT54djb3R0dXFxYIXnm15lWlvMvpVi\
      TkxbyKuXa01KVMa9mmdYZFWi44djbnJzdXJwX5HqoGJhV2TTr5ZrUEpx0JyVck5IZdGunW9WX1e13olkbHJzdXNvXZ3qpGldT3XSopx2Sj6GzpaZ\
      fEs+ctejn3pWWFzI141laXFzdHNtW6bmp3ZZTpbUlZt6QDeevYuUgk02etOaoolYUmnczpNoaHF0cnFsW6zjq4JXR6vRiZyOYGnAsoGQlXFYo8eR\
      opRZTnfpxJhrZ3B1c3FtXLfcqZFOY8e1kZWfxcqyn4yKnLTFzqSXmpp4Q5votKdsZnRzc25rZMTSn7GwztagjZeSnJiQi4iMk5mbm5WWnKrAu9fL\
      sqtwZ3Nzc3VmZM7OnbPHvaaMlJyQjYuLjY+Pjo2Oj5ObmpmyxM+yrq11aHJ0dHBndNnOoqGil5SdnZSRkJKTk5GNjI+UmZmZm52hoKWju7Z9aHF1\
      dG9sc7GzsK2eop2il5GXkZCOjo+QkpKSk5eYnqSkpKu5uqp7anF1dXRvZG98mquupZmWlpmYkZSUkZCSlZaVlJWdnZiks7GphnlrbHN0dnFxbWRf\
      aHyep6aenJmQkZaXlJGPkZWYmpmcnaOzqodmYWFobnR2d3VxcGxqY1lqlKSdmJeVm5ORk5WWlZWWmJqZoKmdb1thaWpvb3F2d3VzcGxqaGNbXX6m\
      nZKal5eWl5WUl5iXmJqcqpFhVmNnaWttcHN0dnRzcG1raGRhWVx3n6CTl5eWl5aWmZiWmJqoil5XYGNlaGxucHJ0dXNycG1qaGViXVRSfZ+XlpiX\
      lpaYmJaXmqWNXkxaYWFnaGtucHN2d3Z1c3Bta2hlYWBUUoWom5ycmpucmZufophgTVxhYGZqa25xc3Z4e3t5d3RycG1qZGJiT2SkrZ6hn6GgnaSo\
      om1UWWJiZm1scHN1dnl6e3t6eXZ1cm9raWBhYFF9u6eioaWioqykjFNbYGBla25xc3V2d3l7fX18fHl3dXJua2ZhZlddo72mpKenqbCXaVlfYGNr\
      bW90dXd4enx9fX18fHp4dnRwamhlX2NYc8urp6mprK+KTl9gYmVpb3NydXd5enx9fXx8fHp5d3VxbmdnYmReV6rKoLCntaJmW2FjZWhscHN1dnh6\
      e3x9goKAf39/fXt3c25uaWpoW4fYtq+0uo5iZGhpbG9zdnl7fH5/gIGBg4OCgYCBf3x5dXJwbG1uY2bM0K6/t3dkbGtsb3F1enx9foCBgoODgoKB\
      gYCAf316dXJvbWxva1yq5bXBqGtrbm1ub3F1e31/f3+BgYKCgoKBgYGAf316d3Nwb21tcGKG6sW/lWdwbm9wcXN3fH6AgH+AgIGBgYKBgoGAfn17\
      eHNycXBucmlz3tu7h2pycHFxc3V5fH5/gH+Afn5/gYGBgYCAf317eHV0cXNwc3Fqxe2xfG5zcnJzdXZ4fH5+f3+Afn5/gYGBgYCAf357eHZ1cXVz\
      c3VlrvWndHF1dHR0dXZ5fH5/f3+Afn+AgICBgICAf358eHZ2dXV1dXZpmviecnN3dXV0dXd5fX5/f3+Afn+AgICBgICAf359eXd2dnZ2dndojeqV\
      cXV3dXZ2d3d5fX9/f3+Af3+AgYGAgH+Af399enh2dnd3d3lug9mQcHh3dnZ4d3d6fn5/f4CAf39/gIB/f39/f359enh3d3l4eHlyfcmOcHt3d3d4\
      eHl7fn5/gH9/f4CAgIB/f35/fn59e3h4eHl5eHp0fb+OcXt4eHl5eXl8foCAgH9+fn+AgICAf3+AgH9+fHl5ent7enp2gbOOdXp5e3p6enl9gIB/\
      f39/fn9/gICAgICAgIB/fXt7e3x8e3t6f5mGent6fHx7e3t+gICAf35/f4B/gICAgICBgYGAfnx8fH19fHx9eoB7fH18fH18fH19f4GAf35/foCA\
      gICAgICBgYGAfn19fX19fH18fHx9fX19fn19fX19gIB/fn+Af4CA
      """
  }

  extension OfflineCatalogRow {
    /// True when this is the stamped promo of `ordinary`, such as PDOM 86s of DOM 86.
    func isStampedPromo(_ suffix: String, of ordinary: OfflineCatalogRow) -> Bool {
      set == "p" + ordinary.set && collectorNumber == ordinary.collectorNumber + suffix
    }

    /// True for the planeswalkers sold at San Diego Comic-Con, whose small print says "SDCC".
    var isComicConPromo: Bool {
      ["psdc", "ps14", "ps15", "ps16", "ps17", "ps18", "ps19"].contains(set)
    }
  }
