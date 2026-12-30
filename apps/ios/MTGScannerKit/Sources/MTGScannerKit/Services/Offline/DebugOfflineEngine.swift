#if DEBUG
  import CoreML
  import Foundation

  actor DebugOfflineEngine {
    private let worker: OfflineWorker
    private let queue = DispatchQueue(
      label: "com.mtgscanner.debug-offline-recognition", qos: .userInitiated)

    init(bundle: Bundle = .main) {
      worker = OfflineWorker(root: bundle.resourceURL?.appendingPathComponent("OfflineRecognition"))
    }

    func recognize(_ jpeg: Data) throws -> RecognizedCard {
      try Task.checkCancellation()
      return try queue.sync { try worker.recognize(jpeg) }
    }
  }

  // Access is confined to DebugOfflineEngine's private serial queue, never the main thread.
  private final class OfflineWorker {
    private let root: URL?
    private var resources: OfflineResources?

    init(root: URL?) { self.root = root }

    func recognize(_ jpeg: Data) throws -> RecognizedCard {
      if resources == nil {
        guard let root else { throw OfflineError.missingAssets }
        resources = try OfflineResources(root: root)
      }
      guard let resources else { throw OfflineError.missingAssets }
      let pixels = try OfflinePixels.decode(jpeg)
      let query = try resources.encode(pixels.tensor())
      let search = try OfflineRetrieval.search(query, assets: resources.assets)
      let evidence = try OfflineVision.evidence(
        jpeg: jpeg, pixels: pixels, top: search.top, routing: resources.routing
      )
      let chosen = try resources.routing.choose(
        name: evidence.name, pair: evidence.pair, search: search)
      return chosen.recognizedCard()
    }
  }

  private final class OfflineResources {
    let assets: OfflineAssets
    let routing: OfflineRouting
    private let model: MLModel

    init(root: URL) throws {
      assets = try OfflineAssets(root: root)
      routing = try OfflineRouting(assets: assets)
      let configuration = MLModelConfiguration()
      configuration.computeUnits = .cpuOnly
      model = try MLModel(
        contentsOf: root.appendingPathComponent("clip-image-fp32.mlmodelc"),
        configuration: configuration
      )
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
#endif
