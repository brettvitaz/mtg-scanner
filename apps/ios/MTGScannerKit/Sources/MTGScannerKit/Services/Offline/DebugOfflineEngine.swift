import CoreML
import Foundation

  actor DebugOfflineEngine {
    private let worker: OfflineWorker
    private let log: OfflineRunLog?
    private let queue = DispatchQueue(
      label: "com.mtgscanner.debug-offline-recognition", qos: .userInitiated)

    init(bundle: Bundle = .main, log: OfflineRunLog? = OfflineRunLog.ofThisBuild) {
      worker = OfflineWorker(root: bundle.resourceURL?.appendingPathComponent("OfflineRecognition"))
      self.log = log
    }

    /// Automatic captures throw an `OfflineError.isDrop` error for pictures that can't be a new card.
    func recognize(_ jpeg: Data, automatic: Bool = false) throws -> OfflineScan {
      try Task.checkCancellation()
      let result = try queue.sync { try worker.recognize(jpeg, automatic: automatic) }
      log?.record(result, jpeg: jpeg)
      return OfflineScan(
        card: try result.card(automatic: automatic), id: result.id, replaces: result.replacement?.id)
    }
  }

  struct OfflineRecognition: Sendable {
    let choice: OfflineChoice
    let text: OfflineText
    /// Seconds spent in each stage. `load` is nonzero only for the first card after launch.
    let seconds: [String: Double]
    /// How closely this picture matches the last kept one of the same name.
    let repeatMatch: OfflineSameScan.Match?
    let details: OfflineCardDetails?
    var id = UUID()
    /// The last kept capture, when this is a better picture of the same card.
    var replacement: OfflineReplacement?

    var isRepeat: Bool { repeatMatch?.isSame ?? false }

    /// Station needs a readable title here: a card held in a hand can show its rules text too.
    private var showsNoCard: Bool {
      choice.verdict == .nothing || (choice.verdict == .unlisted && choice.nameScore == 0)
    }

    func isKept(automatic: Bool) -> Bool {
      !automatic || (!isRepeat && !showsNoCard && choice.verdict != .covered)
    }

    func card(automatic: Bool) throws -> RecognizedCard {
      var card = try matchedCard(automatic: automatic)
      card.isNameUncertain = !choice.isNameSure || card.scryfallId == nil
      card.printingConfidence = choice.printingConfidence
      card.isFoilAssumed = choice.isFoilAssumed
      return card
    }

    private func matchedCard(automatic: Bool) throws -> RecognizedCard {
      if automatic {
        if choice.verdict == .covered { throw OfflineError.coveredCard }
        if showsNoCard { throw OfflineError.noCard }
        if isRepeat { throw OfflineError.repeatedScan }
      }
      switch choice.verdict {
      case .match, .covered:
        return choice.row.recognizedCard(confident: choice.confident, foil: choice.foil, details: details)
      case .unlisted:
        return RecognizedCard(
          title: choice.row.name, foil: choice.foil, notes: "Not in the card data. Check the card.")
      case .nothing: return RecognizedCard(notes: "Not in the card data. Check the card.")
      }
    }
  }

  // Access is confined to DebugOfflineEngine's private serial queue, never the main thread.
  private final class OfflineWorker {
    private let root: URL?
    private var resources: OfflineResources?
    private var lastScan = OfflineLastScan()

    init(root: URL?) { self.root = root }

    func recognize(_ jpeg: Data, automatic: Bool) throws -> OfflineRecognition {
      var timer = OfflineStageTimer()
      let resources = try timer.measure("load") { try loadedResources() }
      let pixels = try timer.measure("decode") { try OfflinePixels.decode(jpeg) }
      let reading = try read(jpeg, pixels: pixels, resources: resources, timer: &timer)
      let (card, text) = (reading.card, reading.text)
      let choice = try timer.measure("choose") {
        try resources.chooser.choose(
          search: reading.search, text: text, rules: { try resources.rules().matches(text.topToBottom) },
          listMark: { try reading.split.map { try $0.listMark(resources.listMark) } ?? listMark(resources, reading) },
          foilStar: { try reading.split == nil ? OfflineFoilStar.score(card) : nil },
          promoStamp: { try reading.split.map { try $0.promoStamp() } ?? OfflinePromoStamp.score(card) },
          goldBorder: { OfflineGoldBorder.read(card) },
          dateStamp: { try OfflineVision.lines(on: card.region(OfflineArtStamp.dateRegion), words: []) },
          planeswalkerStamp: { try OfflineArtStamp.planeswalkerScore(card) })
      }
      let scan = timer.measure("shrink") { try? OfflineSameScan(pixels) }
      let match = timer.measure("compare") { lastScan.match(name: choice.row.name, scan: scan) }
      let frame = automatic ? timer.measure("frame") { OfflineFrame(pixels) } : nil
      let replacement = timer.measure("replace") {
        frame.flatMap { lastScan.replacement(name: choice.row.name, frame: $0) }
      }
      var result = OfflineRecognition(choice: choice, text: text, seconds: timer.seconds, repeatMatch: match,
        details: resources.details.details(id: choice.row.id))
      if result.isKept(automatic: automatic) {
        result.replacement = replacement
        lastScan.keep(name: choice.row.name, scan: scan, frame: frame, id: result.id)
      } else if choice.verdict == .covered {
        lastScan.protect()
      }
      return result
    }

    private func listMark(_ resources: OfflineResources, _ reading: Reading) throws -> OfflineListMark.Reading? {
      try resources.listMark.reading(reading.card, around: reading.text.full + reading.text.footer)
    }

    private struct Reading {
      /// The picture, turned over if it shows a split card upside down.
      var card: OfflinePixels
      var search: OfflineSearchResult
      var text = OfflineText()
      var split: OfflineSplitCard?
    }

    private func read(
      _ jpeg: Data, pixels: OfflinePixels, resources: OfflineResources, timer: inout OfflineStageTimer
    ) throws -> Reading {
      let query = try timer.measure("encode") { try resources.encode(pixels.tensor()) }
      let search = try timer.measure("search") { try OfflineRetrieval.search(query, assets: resources.assets) }
      var reading = Reading(card: pixels, search: search)
      var full = try timer.measure("textCard") { try OfflineVision.lines(jpeg: jpeg, words: search.words) }
      try timer.measure("turnOver") {
        let turned = try OfflineSplitCard.turnedOver(pixels, lines: full, search: search) {
          try OfflineRetrieval.search(resources.encode($0.tensor()), assets: resources.assets)
        }
        guard let turned else { return }
        reading = Reading(card: turned.card, search: turned.search)
        full = try OfflineVision.lines(on: turned.card, words: turned.search.words)
      }
      (reading.text, reading.split) = try readDetails(
        reading.card, full: full, words: reading.search.words, timer: &timer)
      return reading
    }

    private func readDetails(
      _ pixels: OfflinePixels, full: [OfflineTextLine], words: [String], timer: inout OfflineStageTimer
    ) throws -> (text: OfflineText, split: OfflineSplitCard?) {
      let title = try timer.measure("textTitle") {
        try OfflineVision.lines(in: OfflineVision.titleRegion, of: pixels, words: words)
      }
      let split = try timer.measure("turn") { try OfflineSplitCard(pixels, lines: full) }
      let footer = try timer.measure("textFooter") {
        try OfflineVision.lines(in: OfflineVision.footerRegion, of: pixels, words: words)
      }
      let halves = try timer.measure("textHalves") { try split?.footer(words: words) }
      return (OfflineText(full: full, title: title, footer: footer, halves: halves), split)
    }

    private func loadedResources() throws -> OfflineResources {
      if let resources { return resources }
      guard let root else { throw OfflineError.missingAssets }
      let loaded = try OfflineResources(root: root)
      resources = loaded
      return loaded
    }
  }

  private struct OfflineStageTimer {
    private(set) var seconds = [String: Double]()

    mutating func measure<T>(_ stage: String, _ work: () throws -> T) rethrows -> T {
      let start = ContinuousClock.now
      let result = try work()
      seconds[stage] = (ContinuousClock.now - start) / .seconds(1)
      return result
    }
  }

  private final class OfflineResources {
    let assets: OfflineAssets
    let chooser: OfflineChooser
    let listMark: OfflineListMark
    let details: OfflineCardDetails.Table
    private let normalizer: OfflineNormalizer
    private var rulesIndex: OfflineRulesIndex?
    private let model: MLModel

    init(root: URL) throws {
      assets = try OfflineAssets(root: root)
      normalizer = try OfflineNormalizer(url: root.appendingPathComponent("unicode.json"))
      chooser = OfflineChooser(catalog: assets.catalog, normalizer: normalizer)
      listMark = try OfflineListMark(
        template: OfflineAssets.load(OfflineListMark.Template.self, "list-mark.json", root))
      details = try OfflineCardDetails.Table(url: root.appendingPathComponent(OfflineCardDetails.Table.fileName))
      let configuration = MLModelConfiguration()
      configuration.computeUnits = .cpuOnly
      model = try MLModel(
        contentsOf: root.appendingPathComponent("clip-image-fp32.mlmodelc"),
        configuration: configuration
      )
    }

    /// Built for the first card without a clear title.
    func rules() throws -> OfflineRulesIndex {
      if let rulesIndex { return rulesIndex }
      var names = [String: String]()
      var seen = Set<String>()
      for row in assets.catalog where seen.insert(row.name).inserted { names[row.id] = row.name }
      let texts = try details.rulesTexts { names[$0] != nil }
      let index = OfflineRulesIndex(
        texts: Dictionary(uniqueKeysWithValues: names.map { ($1, "\(texts[$0] ?? "") \($1)") }),
        normalizer: normalizer)
      rulesIndex = index
      return index
    }

    func encode(_ tensor: [Float]) throws -> [Float] {
      guard tensor.count == 150_528 else { throw OfflineError.invalidTensor }
      let array = try MLMultiArray(shape: [1, 3, 224, 224], dataType: .float32)
      guard array.strides.map(\.intValue) == [150_528, 50_176, 224, 1] else {
        throw OfflineError.invalidTensor
      }
      try tensor.withUnsafeBufferPointer { buffer in
        guard let source = buffer.baseAddress else { throw OfflineError.invalidTensor }
        array.dataPointer.bindMemory(to: Float.self, capacity: tensor.count).update(
          from: source, count: tensor.count
        )
      }
      let input = try MLDictionaryFeatureProvider(dictionary: [
        "pixels": MLFeatureValue(multiArray: array)
      ])
      guard
        let output = try model.prediction(from: input).featureValue(for: "embedding")?
          .multiArrayValue,
        output.count == 512
      else { throw OfflineError.invalidTensor }
      let query = (0..<512).map { output[$0].floatValue }
      guard query.allSatisfy(\.isFinite) else { throw OfflineError.invalidTensor }
      return query
    }
  }
