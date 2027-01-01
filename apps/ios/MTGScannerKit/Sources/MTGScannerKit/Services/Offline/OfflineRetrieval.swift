#if DEBUG
  import Accelerate
  import Foundation

  struct OfflineSearchResult {
    let top: [OfflineCatalogRow]
    let scores: [String: Float]

    var bestScore: Float? { scores.values.max() }

    /// The names found, which the text recognizer is offered as likely words.
    var words: [String] { Set(top.flatMap(\.aliases)).sorted() }
  }

  enum OfflineRetrieval {
    private static let resultCount = 20

    /// Scores every printing by its closest reference image; two-faced cards have several.
    static func search(_ query: [Float], assets: OfflineAssets) throws -> OfflineSearchResult {
      let index = assets.index
      guard query.count == index.dimensions, query.allSatisfy(\.isFinite) else {
        throw OfflineError.invalidTensor
      }
      let vectorScores = try multiply(assets.vectors, rows: index.vectorOwners.count, query: query)
      guard vectorScores.allSatisfy(\.isFinite) else { throw OfflineError.invalidTensor }
      var scores = [Float](repeating: -.infinity, count: assets.catalog.count)
      for (vector, owner) in index.vectorOwners.enumerated() {
        scores[owner] = max(scores[owner], vectorScores[vector])
      }
      return OfflineSearchResult(
        top: best(scores, count: resultCount).map { assets.catalog[$0] },
        scores: Dictionary(uniqueKeysWithValues: zip(assets.catalog.map(\.id), scores)))
    }

    private static func multiply(_ data: Data, rows: Int, query: [Float]) throws -> [Float] {
      var result = [Float](repeating: 0, count: rows)
      try data.withUnsafeBytes { bytes in
        try query.withUnsafeBufferPointer { vector in
          try result.withUnsafeMutableBufferPointer { output in
            guard let matrix = bytes.bindMemory(to: Float.self).baseAddress,
              let input = vector.baseAddress, let destination = output.baseAddress
            else { throw OfflineError.invalidTensor }
            cblas_sgemv(
              CblasRowMajor, CblasNoTrans, Int32(rows), Int32(query.count),
              1, matrix, Int32(query.count), input, 1, 0, destination, 1)
          }
        }
      }
      return result
    }

    // Stable score/row ordering preserves the audited per-card policy, including near ties.
    static func best(_ scores: [Float], count: Int) -> [Int] {
      var heap = [Int]()
      func worse(_ left: Int, _ right: Int) -> Bool {
        scores[left] < scores[right] || (scores[left] == scores[right] && left > right)
      }
      for index in scores.indices {
        if heap.count < count {
          heap.append(index)
          var child = heap.count - 1
          while child > 0 {
            let parent = (child - 1) / 2
            if !worse(heap[child], heap[parent]) { break }
            heap.swapAt(child, parent)
            child = parent
          }
        } else if let first = heap.first, worse(first, index) {
          heap[0] = index
          siftDown(&heap, worse: worse)
        }
      }
      return heap.sorted { worse($1, $0) }
    }

    private static func siftDown(_ heap: inout [Int], worse: (Int, Int) -> Bool) {
      var parent = 0
      while true {
        let left = parent * 2 + 1
        if left >= heap.count { return }
        let right = left + 1
        let child = right < heap.count && worse(heap[right], heap[left]) ? right : left
        if !worse(heap[child], heap[parent]) { return }
        heap.swapAt(parent, child)
        parent = child
      }
    }
  }
#endif
