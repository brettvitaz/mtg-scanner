#if DEBUG
  import Foundation
  enum OfflineFooter {
    private static func capture(_ pattern: String, _ text: String) -> String? {
      guard let re = try? NSRegularExpression(pattern: pattern),
        let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
        let r = Range(m.range(at: 1), in: text)
      else { return nil }
      return String(text[r])
    }
    static func parse(_ lines: [OfflineTextLine], validSets valid: Set<String>) -> [String]? {
      var sets = Set<String>()
      var numbers = Set<String>()
      for line in lines {
        if line.x > 0.42 || line.y + line.height > 0.18 { continue }
        var t = line.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let pattern = #"^([a-z0-9](?:\s*[a-z0-9]){1,4})\s*[•·.*★☆]?\s*en\b"#
        if let re = try? NSRegularExpression(pattern: pattern),
          let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
          let range = Range(m.range(at: 1), in: t) {
          let code = String(t[range]).replacingOccurrences(
            of: #"\s+"#, with: "", options: .regularExpression)
          if valid.contains(code) { t.replaceSubrange(range, with: code) }
        }
        if let s = capture(#"^([a-z0-9]{2,5})\s*[•·.*★☆]?\s*en\b"#, t), valid.contains(s) {
          sets.insert(s)
        }
        let n =
          capture(#"^(\d{1,4}[a-z]?)\s*/\s*(\d{2,4})\s+[curmlp]\b"#, t) ?? capture(
            #"^(\d{3,4}[a-z]?)\s+[curmlp]\b"#, t) ?? capture(#"^[curmlp]\s*(\d{3,4}[a-z]?)\b"#, t)
        if let n = n {
          let normalized = String(n.drop(while: { $0 == "0" }))
          numbers.insert(normalized.isEmpty ? "0" : normalized)
        }
      }
      guard sets.count == 1, numbers.count == 1, let set = sets.first, let number = numbers.first
      else { return nil }
      return [set, number]
    }

  }
#endif
