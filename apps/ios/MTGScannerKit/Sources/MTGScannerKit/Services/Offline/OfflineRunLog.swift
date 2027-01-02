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
      let nameMargin: Double
      let printingMargin: Double
      let printingConfidence: Double?
      let listMark: Double?
      let foilStar: Double?
      let promoStamp: Double?
      let goldBorder: OfflineGoldBorder.Reading?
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

    private struct PhotoEntry: Encodable {
      let cards: Int
      let width: Int
      let height: Int
      let seconds: Double
      let thermalState: Int
      let camera: PhotoCameraSettings?
    }

    private struct FailedReadEntry: Encodable {
      let error: String
      let attempt: Int
      let seconds: Double
    }

#if DEBUG
    static let standard = OfflineRunLog(
      directory: URL.documentsDirectory.appendingPathComponent("OfflineRecognitionRuns"))
#endif

    /// Nil in Release, because the log keeps every picture.
    static var ofThisBuild: OfflineRunLog? {
#if DEBUG
      standard
#else
      nil
#endif
    }

    private static let logger = Logger(subsystem: "MTGScanner", category: "OfflineRecognition")

    let directory: URL

    /// The pictures of every logged scan whose printing was unsure, each with the printing it was given.
    func unsureScans() -> [Data: String] {
      struct Result: Decodable {
        let confident: Bool
        let id: String?
      }
      let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
      var unsure = [Data: String]()
      for file in files where file.pathExtension == "json" {
        guard let data = try? Data(contentsOf: file),
          let result = try? JSONDecoder().decode(Result.self, from: data), !result.confident,
          let scan = try? Data(contentsOf: file.deletingPathExtension().appendingPathExtension("jpg"))
        else { continue }
        unsure[scan] = result.id ?? ""
      }
      return unsure
    }

    /// Writes `<time>-<id>.jpg` and `.json`. A failed write never affects the scan.
    func record(_ result: OfflineRecognition, jpeg: Data) {
      let choice = result.choice
      let entry = Entry(
        id: choice.row.id, name: choice.row.name, set: choice.row.set, number: choice.row.collectorNumber,
        confident: choice.confident, nameScore: choice.nameScore, nameMargin: choice.nameMargin,
        printingMargin: choice.printingMargin, printingConfidence: choice.printingConfidence,
        listMark: choice.listMark, foilStar: choice.foilStar, promoStamp: choice.promoStamp,
        goldBorder: choice.goldBorder,
        foil: choice.foil, verdict: choice.verdict,
        repeated: result.isRepeat, repeatCard: result.repeatMatch?.card, repeatEdge: result.repeatMatch?.edge,
        replaced: result.replacement?.reason,
        seconds: result.seconds,
        thermalState: ProcessInfo.processInfo.thermalState.rawValue, text: result.text)
      write(entry, jpeg: jpeg, to: "\(Self.milliseconds)-\(UUID().uuidString.prefix(8))")
    }

    /// Writes `<time>-photo.json` with how the photo was taken and how long finding its cards took.
    func recordPhoto(cards: Int, size: CGSize, seconds: Double, camera: PhotoCameraSettings? = nil) {
      let entry = PhotoEntry(
        cards: cards, width: Int(size.width), height: Int(size.height), seconds: seconds,
        thermalState: ProcessInfo.processInfo.thermalState.rawValue, camera: camera)
      write(entry, jpeg: nil, to: "\(Self.milliseconds)-photo")
    }

    /// Writes `<time>-<id>-failed-read.json` when the text of a crop couldn't be read. A crop without text has no such
    /// file. A failure at the second try means that the app went on without the text.
    func recordFailedRead(_ error: Error, attempt: Int, seconds: Double) {
      write(
        FailedReadEntry(error: String(describing: error), attempt: attempt, seconds: seconds), jpeg: nil,
        to: "\(Self.milliseconds)-\(UUID().uuidString.prefix(8))-failed-read")
    }

    private static var milliseconds: Int { Int(Date.now.timeIntervalSince1970 * 1000) }

    private func write(_ entry: some Encodable, jpeg: Data?, to name: String) {
      let file = directory.appendingPathComponent(name)
      do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try jpeg?.write(to: file.appendingPathExtension("jpg"))
        try JSONEncoder().encode(entry).write(to: file.appendingPathExtension("json"))
      } catch {
        Self.logger.warning("Could not save an offline run: \(String(describing: error), privacy: .private)")
      }
    }
  }
