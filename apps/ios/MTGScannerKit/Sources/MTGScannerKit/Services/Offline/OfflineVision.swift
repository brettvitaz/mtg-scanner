#if DEBUG
  import CoreML
  import Foundation
  import Vision

  enum OfflineVision {
    static let titleRegion = [0.04, 0.025, 0.78, 0.16]
    static let footerRegion = [0.015, 0.84, 0.57, 1]

    /// `words` are offered to the recognizer as likely names.
    static func lines(jpeg: Data, words: [String]) throws -> [OfflineTextLine] {
      try recognize(VNImageRequestHandler(data: jpeg, options: [:]), words: words)
    }

    static func lines(on pixels: OfflinePixels, words: [String]) throws -> [OfflineTextLine] {
      try recognize(VNImageRequestHandler(cgImage: pixels.image(), options: [:]), words: words)
    }

    /// Reads an enlarged region and returns its lines in whole-card coordinates.
    static func lines(
      in region: [Double], of pixels: OfflinePixels, words: [String]
    ) throws -> [OfflineTextLine] {
      guard let (crop, actual) = try pixels.optionalOCRCrop(region) else { return [] }
      let lines = try recognize(
        VNImageRequestHandler(cgImage: crop.image(), options: [:]), words: words)
      return lines.map {
        OfflineTextLine(
          text: $0.text, confidence: $0.confidence,
          x: actual[0] + $0.x * (actual[2] - actual[0]),
          y: 1 - actual[3] + $0.y * (actual[3] - actual[1]),
          width: $0.width * (actual[2] - actual[0]), height: $0.height * (actual[3] - actual[1]),
          runsDown: $0.runsDown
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
          x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height, runsDown: runsDown($0)
        )
      }
    }

    private static func runsDown(_ line: VNRecognizedTextObservation) -> Bool? {
      let across = line.topRight.x - line.topLeft.x
      let up = line.topRight.y - line.topLeft.y
      return abs(up) > abs(across) ? up < 0 : nil
    }
  }
#endif
