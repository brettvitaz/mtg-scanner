#if DEBUG
  import Foundation

  /// Finds cards by the words in their text box, for cards whose title can't be read: foils in dim
  /// light often hide the title but not the rules text. Rare words count more than common ones.
  final class OfflineRulesIndex {
    private static let shortestWord = 3
    /// A wrong letter in a shorter word too easily makes another word.
    private static let shortestInexactWord = 5
    private static let inexactWeight = 0.7
    private static let lowestScore = 0.2
    /// Rules text rarely takes more lines than this.
    private static let longestRun = 7

    private struct Word {
      let letters: [UInt32]
      var cards: [Int32]
      var weight = 0.0
    }

    private let normalizer: OfflineNormalizer
    private let names: [String]
    private let lengths: [Double]
    private let words: [Word]
    private let wordsByText: [String: Int]
    private let wordsByLength: [Int: [Int]]

    /// `texts` holds the rules text, types and name of each card, by name.
    init(texts: [String: String], normalizer: OfflineNormalizer) {
      self.normalizer = normalizer
      names = texts.keys.sorted()
      var words = [Word]()
      var wordsByText = [String: Int]()
      var cardWords = [[Int]]()
      for (card, name) in names.enumerated() {
        let found = Self.words(texts[name] ?? "", normalizer).map { text in
          if let word = wordsByText[text] { return word }
          words.append(Word(letters: text.unicodeScalars.map(\.value), cards: []))
          wordsByText[text] = words.count - 1
          return words.count - 1
        }
        for word in found { words[word].cards.append(Int32(card)) }
        cardWords.append(found)
      }
      for word in words.indices {
        words[word].weight = log(Double(names.count) / Double(words[word].cards.count))
      }
      lengths = cardWords.map { found in
        found.reduce(0) { $0 + words[$1].weight * words[$1].weight }.squareRoot()
      }
      wordsByLength = Dictionary(grouping: words.indices, by: { words[$0].letters.count })
      self.words = words
      self.wordsByText = wordsByText
    }

    /// How well the recognized lines fit each plausible card, from 0 to 1. The lines go from top to bottom.
    /// Each run of neighboring lines counts on its own, so flavor text can't hide a good match.
    func matches(_ lines: [String]) -> [String: Double] {
      let read = lines.map(readWords)
      var best = scores(read.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: max) })
      for first in read.indices {
        var run = [Int: Double]()
        for line in read[first...].prefix(Self.longestRun) {
          run.merge(line, uniquingKeysWith: max)
          best.merge(scores(run), uniquingKeysWith: max)
        }
      }
      return best
    }

    private func readWords(_ line: String) -> [Int: Double] {
      Self.words(line, normalizer).reduce(into: [:]) { $0.merge(known($1), uniquingKeysWith: max) }
    }

    private func scores(_ read: [Int: Double]) -> [String: Double] {
      let length = read.reduce(0) { $0 + pow($1.value * words[$1.key].weight, 2) }.squareRoot()
      guard length > 0 else { return [:] }
      var scores = [Double](repeating: 0, count: names.count)
      var shared = [Int](repeating: 0, count: names.count)
      for (word, weight) in read {
        for card in words[word].cards {
          scores[Int(card)] += weight * words[word].weight * words[word].weight
          shared[Int(card)] += 1
        }
      }
      var result = [String: Double]()
      for card in names.indices where shared[card] > 1 {
        let score = scores[card] / (length * lengths[card])
        if score >= Self.lowestScore { result[names[card]] = score }
      }
      return result
    }

    private func known(_ text: String) -> [Int: Double] {
      if let word = wordsByText[text] { return [word: 1] }
      let letters = text.unicodeScalars.map(\.value)
      guard letters.count >= Self.shortestInexactWord else { return [:] }
      let similar = (letters.count - 1...letters.count + 1).flatMap { wordsByLength[$0] ?? [] }.filter {
        OfflineTitleIndex.distance(letters, words[$0].letters, limit: 1) != nil
      }
      return Dictionary(uniqueKeysWithValues: similar.map { ($0, Self.inexactWeight) })
    }

    private static func words(_ text: String, _ normalizer: OfflineNormalizer) -> Set<String> {
      Set(normalizer.normalize(text).split(separator: " ").map(String.init).filter {
        $0.unicodeScalars.count >= shortestWord && $0.contains(where: \.isLetter)
      })
    }
  }
#endif
