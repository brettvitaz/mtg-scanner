#if DEBUG
  import Foundation
  import OSLog

  /// Keeps each local scan with its result in the app's Documents folder, so that accuracy and
  /// speed can be checked afterwards. Nothing is uploaded.
  struct OfflineRunLog: Sendable {
    private struct Entry: Encodable {
      let id: String
      let name: String
      let set: String
      let number: String
      let confident: Bool
      let nameScore: Double
      let printingMargin: Double
      let listMark: Double?
      let foil: Bool?
      let verdict: OfflineVerdict
      let repeated: Bool
      let repeatCard: Double?
      let repeatEdge: Double?
      let replaced: OfflineReplacement.Reason?
      let seconds: [String: Double]
      let thermalState: Int
      let text: OfflineText
    }

    static let standard = OfflineRunLog(
      directory: URL.documentsDirectory.appendingPathComponent("OfflineRecognitionRuns"))
    private static let logger = Logger(subsystem: "MTGScanner", category: "OfflineRecognition")

    let directory: URL

    /// The pictures of every logged scan whose printing was unsure.
    func unsureScans() -> Set<Data> {
      struct Result: Decodable { let confident: Bool }
      let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
      let unsure = files.filter { file in
        guard file.pathExtension == "json", let data = try? Data(contentsOf: file) else { return false }
        return (try? JSONDecoder().decode(Result.self, from: data))?.confident == false
      }
      return Set(unsure.compactMap { try? Data(contentsOf: $0.deletingPathExtension().appendingPathExtension("jpg")) })
    }

    /// Writes `<time>-<id>.jpg` and `.json`. A failed write never affects the scan.
    func record(_ result: OfflineRecognition, jpeg: Data) {
      let choice = result.choice
      let entry = Entry(
        id: choice.row.id, name: choice.row.name, set: choice.row.set, number: choice.row.collectorNumber,
        confident: choice.confident, nameScore: choice.nameScore, printingMargin: choice.printingMargin,
        listMark: choice.listMark, foil: choice.foil, verdict: choice.verdict,
        repeated: result.isRepeat, repeatCard: result.repeatMatch?.card, repeatEdge: result.repeatMatch?.edge,
        replaced: result.replacement?.reason,
        seconds: result.seconds,
        thermalState: ProcessInfo.processInfo.thermalState.rawValue, text: result.text)
      let time = Int(Date.now.timeIntervalSince1970 * 1000)
      let file = directory.appendingPathComponent("\(time)-\(UUID().uuidString.prefix(8))")
      do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try jpeg.write(to: file.appendingPathExtension("jpg"))
        try JSONEncoder().encode(entry).write(to: file.appendingPathExtension("json"))
      } catch {
        Self.logger.warning("Could not save an offline run: \(String(describing: error), privacy: .private)")
      }
    }
  }
#endif
