import Foundation

  struct OfflineChoice: Sendable {
    let row: OfflineCatalogRow
    /// True only when the text or the image clearly separates this printing from every other one.
    let confident: Bool
    let nameScore: Double
    /// How far the name leads the next best one.
    let nameMargin: Double
    let printingMargin: Double
    let listMark: Double?
    /// Nil when neither the printing nor the card's own marks settle the finish.
    let foil: Bool?
    let verdict: OfflineVerdict
    /// False when neither the name nor the set and number could be read.
    var isNameSure = true
    /// True when `foil` comes only from the printing, which has no other finish, and not from a mark on the card.
    var isFoilAssumed = false
    /// Nil when no printing in question could carry the star.
    var foilStar: Double?
    /// Nil when no printing of this card carries the stamp.
    var promoStamp: Double?
    /// Nil when no printing of this card has a gold border.
    var goldBorder: OfflineGoldBorder.Reading?
    /// Nil when no stamp was seen on the art.
    var artStamp: OfflineArtStamp.Reading?
  }

  enum OfflineVerdict: String, Codable, Sendable {
    case match
    /// Another card shows behind this one.
    case covered
    /// A card named by its title or by clear rules text, but which looks like no printing in the data.
    case unlisted
    /// Neither a readable name nor a good match: an empty station, a hand or a held card.
    case nothing
  }

  /// Picks the name, then the printing, by adding up partial evidence from the image and the text.
  /// The weights were set on 1,200 scans and checked on 600 others; see the plan document.
  final class OfflineChooser {
    private struct PrintedCode: Hashable {
      let set: String
      let number: String
    }

    private struct Ranked {
      let row: OfflineCatalogRow
      let score: Double
    }

    private struct ListDecision {
      let ranked: [Ranked]
      var mark: Double?
      /// False when a List twin exists but the crop hides the corner that tells them apart, or the mark is unclear.
      var settled = true
    }

    private struct StampDecision {
      var score: Double?
      /// Set when the stamp was seen. It then takes the place of the star.
      var found: StarDecision?
    }

    private struct ArtStampDecision {
      let ranked: [Ranked]
      var reading: OfflineArtStamp.Reading?
      /// The ordinary printing that a stamped promo took the place of. The small print is the same.
      var ordinary: OfflineCatalogRow?
    }

    private struct BorderDecision {
      let ranked: [Ranked]
      var reading: OfflineGoldBorder.Reading?
      var isGold = false
      /// False when the border is unclear, or when several gold-bordered copies exist.
      var settled = true
    }

    private struct StarDecision {
      let ranked: [Ranked]
      var score: Double?
      var isFoil = false
      /// False when the star, or the lack of a clear view of it, leaves more than one printing open.
      var settled = true
    }

    /// Foils got their star in 1999, and the frame without it came in 2003.
    private static let starYears = 1999...2003
    /// Image evidence closer than this can't tell two printings apart.
    private static let lookalikeMargin = 1.0

    /// Image similarity relative to the best image match, on the same scale as the other evidence.
    private static let imageWeight = 12.0
    /// Of 527 altered pictures with a visible gold border, 2 leaned this far to the original's picture.
    private static let clearLean = 0.04 * imageWeight
    /// A gold border is sure when the picture leans this far to its own copy. In very warm light white looks gold.
    private static let sureLean = 0.01 * imageWeight
    private static let oddPenalty = 4.0
    /// Unsure results below this match no printing in the data. A real French card matched at 0.787.
    private static let listedSimilarity: Float = 0.75
    private static let clearMargin = 1.5
    private static let clearTitle = 0.85
    /// Rules text this close names a card that has no readable title and matches no picture well.
    /// Automatic Station captures drop such a card anyway; see `OfflineRecognition.isKept`.
    private static let clearRules = 0.8
    private static let rulesWeight = 3.0

    let validSets: Set<String>
    let normalizer: OfflineNormalizer
    private let titles: OfflineTitleIndex
    private let rowsByName: [String: [OfflineCatalogRow]]
    private let rowsByCode: [PrintedCode: [OfflineCatalogRow]]

    init(catalog: [OfflineCatalogRow], normalizer: OfflineNormalizer) {
      self.normalizer = normalizer
      validSets = Set(catalog.map(\.set))
      var byName = [String: [OfflineCatalogRow]]()
      var byCode = [PrintedCode: [OfflineCatalogRow]]()
      var aliases = [String: [String]]()
      for row in catalog {
        aliases[row.name] = row.aliases
        for alias in Set(row.aliases) { byName[alias, default: []].append(row) }
        byCode[Self.printedCode(row, normalizer), default: []].append(row)
      }
      rowsByName = byName
      rowsByCode = byCode
      titles = OfflineTitleIndex(names: aliases, normalizer: normalizer)
    }

    /// `rules` scores names by the card's rules text and is read only when no title is clear.
    /// `listMark` is read only when the best printing has a List twin, `foilStar` and `promoStamp` only when a
    /// printing of the card may carry them, and `goldBorder` only when a printing of the card has one.
    /// `dateStamp` reads the lower right of the art, and `planeswalkerStamp` looks for the symbol there. Both are
    /// used only when the best printing has such a promo.
    func choose(
      search: OfflineSearchResult, text: OfflineText, rules: () throws -> [String: Double] = { [:] },
      listMark: () throws -> OfflineListMark.Reading?, foilStar: () throws -> Double? = { nil },
      promoStamp: () throws -> Double? = { nil },
      goldBorder: () -> OfflineGoldBorder.Reading? = { nil }, dateStamp: () throws -> [OfflineTextLine] = { [] },
      planeswalkerStamp: () throws -> Double? = { nil }
    ) throws -> OfflineChoice {
      guard let closest = search.top.first, let bestScore = search.scores[closest.id] else {
        throw OfflineError.noCandidates
      }
      let image = { (row: OfflineCatalogRow) in
        Self.imageWeight * Double((search.scores[row.id] ?? -9) - bestScore)
      }
      let footer = OfflineFooter(
        text.full + text.footer, halves: text.halves ?? [], validSets: validSets, normalizer: normalizer)
      let titleScores = titleScores(text, top: search.top)
      let isTitleClear = titleScores.values.contains { $0 >= Self.clearTitle }
      let rulesScores = isTitleClear ? [:] : try rules()
      guard let best = bestName(titleScores, rules: rulesScores, top: search.top, footer: footer, image: image) else {
        throw OfflineError.noCandidates
      }
      let border = applyGoldBorder(
        rank(rowsByName[best.name] ?? [], footer: footer, image: image), footer: footer, image: image,
        goldBorder: goldBorder)
      let art = applyArtStamp(
        border, footer: footer, lines: text.full, dateStamp: dateStamp, planeswalkerStamp: planeswalkerStamp)
      let (star, stampScore) = border.isGold || art.ordinary != nil
        ? (StarDecision(ranked: art.ranked, isFoil: art.reading == .prerelease), nil) : try applyFoilMarks(
        art.ranked, footer: footer, image: image, foilStar: foilStar, promoStamp: promoStamp,
        isTight: { OfflineFraming.isTight(text.full) { (titles.matches($0)[best.name] ?? 0) >= Self.clearTitle } })
      let list = try applyListMark(star.ranked, showsCorner: footer.showsCorner, listMark: listMark)
      guard let first = list.ranked.first else { throw OfflineError.noCandidates }
      let margin = border.settled && star.settled && art.reading != .unclear ? Self.lead(list.ranked) : 0
      let nameScore = titleScores[best.name] ?? 0
      let identified = matchesCode(art.ordinary ?? first.row, footer) || nameScore >= Self.clearTitle
      let confident = list.settled && margin >= Self.clearMargin && identified
      let verdict = verdict(
        text, confident: confident, similarity: bestScore,
        isNamed: nameScore > 0 || (rulesScores[best.name] ?? 0) >= Self.clearRules)
      let finish = star.isFoil ? true : finish(
        of: first.row, confident: confident, verdict: verdict, marked: footer.foil)
      return OfflineChoice(
        row: first.row, confident: confident, nameScore: nameScore, nameMargin: best.margin, printingMargin: margin,
        listMark: list.mark, foil: finish, verdict: verdict, isNameSure: identified,
        isFoilAssumed: finish == true && !star.isFoil && footer.foil != true, foilStar: star.score,
        promoStamp: stampScore, goldBorder: border.reading, artStamp: art.reading
      )
    }

    /// `marked` is the finish that a star or dot beside the set code shows.
    private func finish(
      of row: OfflineCatalogRow, confident: Bool, verdict: OfflineVerdict, marked: Bool?
    ) -> Bool? {
      // The finish of the guess says nothing about a card that is not in the data.
      guard verdict != .unlisted else { return marked }
      // A foil-only printing is saved as foil even when unsure, because no other card with that printing exists.
      if row.foil == true { return true }
      return confident ? row.foil ?? marked : marked
    }

    private func verdict(
      _ text: OfflineText, confident: Bool, similarity: Float, isNamed: Bool
    ) -> OfflineVerdict {
      if OfflineLanding.isCovered(text.full, titles: titles, confident: confident, similarity: similarity) {
        return .covered
      }
      guard !confident, similarity < Self.listedSimilarity else { return .match }
      return isNamed ? .unlisted : .nothing
    }

    // MARK: - Name

    private func titleScores(_ text: OfflineText, top: [OfflineCatalogRow]) -> [String: Double] {
      let lines = text.full.filter { $0.y >= 0.72 } + text.title.filter { $0.y >= 0 }
      var scores = [String: Double]()
      for line in lines where line.width >= 0.08 {
        scores.merge(titles.matches(line.text), uniquingKeysWith: max)
      }
      // A name found elsewhere on the card still counts for an image match: split and turned cards.
      let everyLine = Set(text.full.map { normalizer.normalize($0.text) }.filter { $0.unicodeScalars.count >= 4 })
      for row in top where row.aliases.contains(where: { everyLine.contains(normalizer.normalize($0)) }) {
        scores[row.name] = max(scores[row.name] ?? 0, 0.9)
      }
      return scores
    }

    private func bestName(
      _ titleScores: [String: Double], rules: [String: Double], top: [OfflineCatalogRow], footer: OfflineFooter,
      image: (OfflineCatalogRow) -> Double
    ) -> (name: String, margin: Double)? {
      var scores = [String: Double]()
      for name in Set(titleScores.keys).union(rules.keys).union(top.map(\.name)) {
        let rows = rowsByName[name] ?? []
        var score = 3 * (titleScores[name] ?? 0) + (rows.map(image).max() ?? -9 * Self.imageWeight)
        score += Self.rulesWeight * (rules[name] ?? 0)
        if rows.allSatisfy(\.odd) { score -= Self.oddPenalty }
        scores[name] = score
      }
      // A set code and number identify a card even when the title is unreadable.
      for (name, rows) in Dictionary(grouping: identifiedRows(footer), by: \.name) {
        scores[name] = 2.5 + (scores[name] ?? rows.map(image).max() ?? 0)
      }
      let ordered = scores.sorted { ($0.value, $0.key) > ($1.value, $1.key) }
      return ordered.first.map { ($0.key, ordered.count > 1 ? $0.value - ordered[1].value : 9) }
    }

    private func identifiedRows(_ footer: OfflineFooter) -> [OfflineCatalogRow] {
      footer.sets.flatMap { set in
        footer.numbers.flatMap { rowsByCode[PrintedCode(set: set, number: $0)] ?? [] }
      }
    }

    // MARK: - Printing

    private func rank(
      _ rows: [OfflineCatalogRow], footer: OfflineFooter, image: (OfflineCatalogRow) -> Double
    ) -> [Ranked] {
      var artists = [String: Bool]()
      return Self.sorted(rows.map { row in
        let credited = artists[row.artist] ?? isCredited(row.artist, in: footer)
        artists[row.artist] = credited
        let score = image(row) + codeEvidence(row, footer) + yearEvidence(row, footer)
          + (credited ? 1.5 : 0) - rarePrintingPenalty(row)
        return Ranked(row: row, score: score)
      })
    }

    private static func sorted(_ rows: [Ranked]) -> [Ranked] {
      rows.sorted { $0.score == $1.score ? $0.row.id < $1.row.id : $0.score > $1.score }
    }

    private func isCredited(_ artist: String, in footer: OfflineFooter) -> Bool {
      let name = normalizer.normalize(artist)
      return !name.isEmpty && footer.text.contains(name)
    }

    private func codeEvidence(_ row: OfflineCatalogRow, _ footer: OfflineFooter) -> Double {
      let code = Self.printedCode(row, normalizer)
      var score = 0.0
      if footer.sets.contains(code.set) { score += 3 }
      if !footer.numbers.isEmpty { score += Self.reads(code.number, in: footer) ? 3 : -1 }
      return score
    }

    private func yearEvidence(_ row: OfflineCatalogRow, _ footer: OfflineFooter) -> Double {
      guard let distance = footer.years.map({ abs($0 - row.year) }).min() else { return 0 }
      // Cards often carry the year before their release.
      return distance == 0 ? 2 : (distance == 1 ? 0 : -2)
    }

    private func rarePrintingPenalty(_ row: OfflineCatalogRow) -> Double {
      let number = Self.printedCode(row, normalizer).number
      var penalty = 0.0
      if row.promo || !number.allSatisfy(\.isNumber) { penalty += 0.6 }
      if row.set == "plst" { penalty += 0.3 }
      if row.odd { penalty += Self.oddPenalty }
      return penalty
    }

    private func matchesCode(_ row: OfflineCatalogRow, _ footer: OfflineFooter) -> Bool {
      let code = Self.printedCode(row, normalizer)
      return footer.sets.contains(code.set) && Self.reads(code.number, in: footer)
    }

    private func readsNumber(of row: OfflineCatalogRow, _ footer: OfflineFooter) -> Bool {
      Self.reads(Self.printedCode(row, normalizer).number, in: footer)
    }

    private static func reads(_ number: String, in footer: OfflineFooter) -> Bool {
      let digits = number.filter { $0.isASCII && $0.isNumber }
      return footer.numbers.contains(number) || footer.numbers.contains(digits)
    }
  }

  extension OfflineChooser {
    // MARK: - Promo stamp

    /// The stamp belongs to one promo, so the star matters only when no stamp was clearly seen.
    private func applyFoilMarks(
      _ ranked: [Ranked], footer: OfflineFooter, image: (OfflineCatalogRow) -> Double, foilStar: () throws -> Double?,
      promoStamp: () throws -> Double?, isTight: () -> Bool
    ) throws -> (star: StarDecision, stampScore: Double?) {
      let stamp = applyPromoStamp(ranked, footer: footer, promoStamp: promoStamp)
      if let found = stamp.found, found.settled { return (found, stamp.score) }
      let star = try applyFoilStar(ranked, footer: footer, image: image, foilStar: foilStar, isTight: isTight)
      guard var found = stamp.found else { return (star, stamp.score) }
      // A weak match leaves the promo unsure, unless it was clear without the stamp.
      found.score = star.score
      found.settled = star.settled && star.ranked.first?.row.hasPromoStamp == true && Self.leadsClearly(star.ranked)
      return (found, stamp.score)
    }

    private static func leadsClearly(_ ranked: [Ranked]) -> Bool {
      lead(ranked) >= clearMargin
    }

    /// How far the best printing is ahead of the next one.
    private static func lead(_ ranked: [Ranked]) -> Double {
      ranked.count > 1 ? ranked[0].score - ranked[1].score : 9
    }

    /// Only a promo carries the stamp, but blur or glare can hide it, so a missing one means nothing. Other cards
    /// can look like they have one, so a later year, or print that belongs to an ordinary best printing, rules it out.
    private func applyPromoStamp(
      _ ranked: [Ranked], footer: OfflineFooter, promoStamp: () throws -> Double?
    ) -> StampDecision {
      let stamped = ranked.filter(\.row.hasPromoStamp)
      guard let best = ranked.first?.row, let latest = stamped.map(\.row.year).max() else {
        return StampDecision()
      }
      let code = Self.printedCode(best, normalizer)
      let showsCode = footer.sets.contains(code.set) || Self.reads(code.number, in: footer)
      let isLater = footer.years.contains { $0 > latest }
      guard !isLater, best.hasPromoStamp || !showsCode else { return StampDecision() }
      guard let score = optional(promoStamp) ?? nil else { return StampDecision() }
      guard score >= OfflinePromoStamp.seen else { return StampDecision(score: score) }
      let found = StarDecision(ranked: stamped, isFoil: true, settled: score >= OfflinePromoStamp.clear)
      return StampDecision(score: score, found: found)
    }

    // MARK: - Stamp on the art

    /// A stamped promo carries the ordinary small print, so without this it is taken for the ordinary card.
    private func applyArtStamp(
      _ border: BorderDecision, footer: OfflineFooter, lines: [OfflineTextLine],
      dateStamp: () throws -> [OfflineTextLine], planeswalkerStamp: () throws -> Double?
    ) -> ArtStampDecision {
      let ranked = border.ranked
      // The List copies the ordinary card, and its picture can be the closest one.
      guard !border.isGold, let best = ranked.first(where: { $0.row.set != "plst" }) else {
        return ArtStampDecision(ranked: ranked)
      }
      let comicCon = ranked.filter(\.row.isComicConPromo)
      if !comicCon.isEmpty, footer.text.contains("sdcc") { return ArtStampDecision(ranked: comicCon) }
      let promo = { (suffix: String) in ranked.first { $0.row.isStampedPromo(suffix, of: best.row) }?.row }
      var reading: OfflineArtStamp.Reading?
      if let prerelease = promo("s") {
        reading = readDate(year: best.row.year, footer: footer, lines: lines, dateStamp: dateStamp)
        // A release promo, which says "Launch", carries a date too. Every prerelease card is a foil.
        if reading == .prerelease, footer.foil == false || footer.text.contains("launch") { reading = .unclear }
        if reading == .prerelease { return stamped(ranked, as: prerelease, of: best, reading: .prerelease) }
      }
      if let pack = promo("p"), let score = optional(planeswalkerStamp) ?? nil, score >= OfflineArtStamp.seen {
        guard score < OfflineArtStamp.clear else { return stamped(ranked, as: pack, of: best, reading: .promoPack) }
        reading = .unclear
      }
      return ArtStampDecision(ranked: ranked, reading: reading)
    }

    /// Reading the art again takes time, and every prerelease card is a foil.
    private func readDate(
      year: Int, footer: OfflineFooter, lines: [OfflineTextLine], dateStamp: () throws -> [OfflineTextLine]
    ) -> OfflineArtStamp.Reading? {
      let reading = OfflineArtStamp.date(in: OfflineArtStamp.dateLines(lines), year: year)
      guard reading != .prerelease, footer.foil != false else { return reading }
      return OfflineArtStamp.date(in: optional(dateStamp) ?? [], year: year) ?? reading
    }

    /// The promo takes the place of the ordinary printing. It was never reprinted on The List.
    private func stamped(
      _ ranked: [Ranked], as promo: OfflineCatalogRow, of best: Ranked, reading: OfflineArtStamp.Reading
    ) -> ArtStampDecision {
      let others = ranked.filter { ![promo.id, best.row.id].contains($0.row.id) && $0.row.set != "plst" }
      return ArtStampDecision(
        ranked: [Ranked(row: promo, score: best.score)] + others, reading: reading, ordinary: best.row)
    }

    /// A stamp is optional evidence, so a failed search counts as not read.
    private func optional<T>(_ read: () throws -> T) -> T? {
      do {
        return try read()
      } catch {
        print("[OfflineChooser] Stamp search failed: \(error.localizedDescription)")
        return nil
      }
    }

    // MARK: - Gold border

    /// A gold-bordered copy carries the original's small print, so only the border tells them apart. Copies from
    /// several decks differ only in a signature, which is not read.
    private func applyGoldBorder(
      _ ranked: [Ranked], footer: OfflineFooter, image: (OfflineCatalogRow) -> Double,
      goldBorder: () -> OfflineGoldBorder.Reading?
    ) -> BorderDecision {
      let gold = ranked.filter(\.row.hasGoldBorder)
      let others = ranked.filter { !$0.row.hasGoldBorder }
      guard !gold.isEmpty else { return BorderDecision(ranked: ranked) }
      // No copy has a printed set code.
      if let best = others.first?.row, matchesCode(best, footer) { return BorderDecision(ranked: others) }
      guard let reading = goldBorder() else { return BorderDecision(ranked: ranked, settled: false) }
      let lean = others.isEmpty ? 0 : closestPicture(gold, image) - closestPicture(others, image)
      if reading == .gold, lean >= 0 {
        // A white border in warm light can look gold, but the number then belongs to another printing.
        guard footer.numbers.isEmpty || gold.contains(where: { readsNumber(of: $0.row, footer) }) else {
          return BorderDecision(ranked: ranked, reading: reading, settled: false)
        }
        let isClear = others.isEmpty || lean >= Self.sureLean
        return BorderDecision(ranked: gold, reading: reading, isGold: true, settled: isClear && gold.count == 1)
      }
      // A wooden table or warm light can look like a gold border, but the picture is then closer to the original's.
      let isOrdinary = switch reading {
      case .gold: lean < -Self.clearLean
      case .deep: false
      case .enclosed: lean < -Self.sureLean
      case .other: true
      }
      guard isOrdinary, !others.isEmpty else {
        return BorderDecision(ranked: ranked, reading: reading, settled: false)
      }
      return BorderDecision(ranked: others, reading: reading)
    }

    private func closestPicture(_ ranked: [Ranked], _ image: (OfflineCatalogRow) -> Double) -> Double {
      ranked.map { image($0.row) }.max() ?? -.infinity
    }

    // MARK: - Old foils

    /// The star only decides between printings that look alike, and never when both the set code and the number of
    /// the best one were read.
    private func applyFoilStar(
      _ ranked: [Ranked], footer: OfflineFooter, image: (OfflineCatalogRow) -> Double, foilStar: () throws -> Double?,
      isTight: () -> Bool
    ) throws -> StarDecision {
      guard let best = ranked.first?.row else { return StarDecision(ranked: ranked) }
      let lookalikes = ranked.map(\.row).filter { abs(image($0) - image(best)) < Self.lookalikeMargin }
      guard lookalikes.contains(where: { $0.foilStar == true || Self.starYears.contains($0.year) }) else {
        return StarDecision(ranked: ranked)
      }
      let score = try foilStar()
      let isSeen = (score ?? 0) >= OfflineFoilStar.seen
      if matchesCode(best, footer) {
        return StarDecision(ranked: ranked, score: score, isFoil: isSeen && Self.canHaveStar(best))
      }
      // In a tilted or loose crop the star may lie outside the searched corner.
      let isAbsent = score.map { $0 < OfflineFoilStar.absent && isTight() } ?? false
      let excluded = Set(lookalikes.filter {
        isSeen ? !Self.canHaveStar($0) : $0.foilStar == true && $0.foil == true
      }.map(\.id))
      let remaining = ranked.filter { !excluded.contains($0.row.id) }
      guard isSeen || isAbsent || excluded.isEmpty,
        let first = remaining.first?.row, lookalikes.contains(where: { $0.id == first.id })
      else {
        // An unclear corner only matters when an ordinary lookalike exists too.
        let isOpen = isSeen || isAbsent || excluded.count < lookalikes.count
        return StarDecision(ranked: ranked, score: score, settled: !isOpen)
      }
      // The foil copies of an ordinary set carry the same star as a promo.
      let mayBePromo = isSeen && first.foil == nil && lookalikes.contains { $0.foilStar == true && $0.foil == true }
      return StarDecision(ranked: remaining, score: score, isFoil: isSeen, settled: !mayBePromo)
    }

    private static func canHaveStar(_ row: OfflineCatalogRow) -> Bool {
      row.foilStar == true || row.mayHaveFoilStar == true
    }

    // MARK: - List reprints

    /// A List reprint copies the original's set code and number, so only its corner mark differs.
    private func applyListMark(
      _ ranked: [Ranked], showsCorner: Bool, listMark: () throws -> OfflineListMark.Reading?
    ) throws -> ListDecision {
      guard let best = ranked.first else { return ListDecision(ranked: ranked) }
      let code = Self.printedCode(best.row, normalizer)
      let twins = Set(ranked.filter {
        $0.row.set == "plst"
          && (Self.printedCode($0.row, normalizer) == code || best.score - $0.score < Self.clearMargin)
      }.map(\.row.id))
      guard !twins.isEmpty else { return ListDecision(ranked: ranked) }
      let mark = try listMark()
      let seen = mark?.isSeen ?? false
      guard seen || showsCorner else { return ListDecision(ranked: ranked, mark: mark?.score, settled: false) }
      let adjusted = ranked.map {
        twins.contains($0.row.id) ? Ranked(row: $0.row, score: $0.score + (seen ? 8 : -3)) : $0
      }
      return ListDecision(ranked: Self.sorted(adjusted), mark: mark?.score, settled: !(mark?.isUnclear ?? false))
    }

    /// The set and number as printed. List rows store the original as "SET-number".
    private static func printedCode(_ row: OfflineCatalogRow, _ normalizer: OfflineNormalizer) -> PrintedCode {
      var set = normalizer.fold(row.set)
      var number = row.collectorNumber
      if set == "plst", let separator = number.lastIndex(of: "-") {
        set = normalizer.fold(String(number[..<separator]))
        number = String(number[number.index(after: separator)...])
      }
      return PrintedCode(set: set, number: OfflineFooter.withoutLeadingZeros(normalizer.fold(number)))
    }
  }
