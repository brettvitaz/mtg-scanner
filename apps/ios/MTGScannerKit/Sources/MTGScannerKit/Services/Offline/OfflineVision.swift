#if DEBUG
  import CoreML
  import Foundation
  import Vision

  struct OfflineEvidence {
    let name: String?
    let pair: [String]?
  }

  enum OfflineVision {
    static func evidence(
      jpeg: Data, pixels: OfflinePixels, top: [OfflineCatalogRow], routing: OfflineRouting
    ) throws -> OfflineEvidence {
      let words = Array(Set(top.flatMap { [$0.name] + $0.name.components(separatedBy: " // ") }))
        .sorted()
      let original = try recognize(VNImageRequestHandler(data: jpeg, options: [:]), words: words)
      var name = try routing.title(original)
      var pair = OfflineFooter.parse(original, validSets: routing.validSets)
      if name == nil {
        let title = try cropLines(pixels, rectangle: [0.04, 0.025, 0.78, 0.16], words: words)
        name = try routing.title(title)
      }
      if pair == nil {
        let footer = try cropLines(pixels, rectangle: [0.015, 0.84, 0.57, 1], words: words)
        pair = OfflineFooter.parse(footer, validSets: routing.validSets)
      }
      return OfflineEvidence(name: name, pair: pair)
    }

    private static func cropLines(
      _ pixels: OfflinePixels, rectangle: [Double], words: [String]
    ) throws -> [OfflineTextLine] {
      guard let (crop, actual) = try pixels.optionalOCRCrop(rectangle) else { return [] }
      let lines = try recognize(
        VNImageRequestHandler(cgImage: crop.image(), options: [:]), words: words)
      return lines.map {
        OfflineTextLine(
          text: $0.text, confidence: $0.confidence,
          x: actual[0] + $0.x * (actual[2] - actual[0]),
          y: 1 - actual[3] + $0.y * (actual[3] - actual[1]),
          width: $0.width * (actual[2] - actual[0]), height: $0.height * (actual[3] - actual[1])
        )
      }
    }

    private static func recognize(_ handler: VNImageRequestHandler, words: [String]) throws
      -> [OfflineTextLine] {
      try Task.checkCancellation()
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      request.recognitionLanguages = ["en-US"]
      request.usesLanguageCorrection = true
      request.customWords = words
      request.revision = 3
      request.automaticallyDetectsLanguage = false
      for (stage, devices) in try request.supportedComputeStageDevices {
        if let cpu = devices.first(where: {
          if case .cpu = $0 { return true }
          return false
        }) {
          request.setComputeDevice(cpu, for: stage)
        }
      }
      try handler.perform([request])
      return (request.results ?? []).compactMap {
        guard let candidate = $0.topCandidates(1).first else { return nil }
        let bounds = $0.boundingBox
        return OfflineTextLine(
          text: candidate.string, confidence: Double(candidate.confidence),
          x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height
        )
      }
    }
  }
#endif
