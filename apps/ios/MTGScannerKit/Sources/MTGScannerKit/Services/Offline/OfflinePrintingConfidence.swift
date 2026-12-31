#if DEBUG
  /// How often saved scans with evidence like this had the right printing. The scans support a few
  /// steps, not a fine scale; see the plan document for the counts.
  extension OfflineChoice {
    /// Nil for a sure printing, and for a card that claims none.
    var printingConfidence: Double? {
      guard !confident, verdict == .match || verdict == .covered else { return nil }
      if isNameSure { return step(small: 0.2, medium: 0.6, large: 0.9) }
      // Without a readable title or code, a name with a small lead is little more than a guess.
      return nameMargin < 0.5 ? 0.05 : step(small: 0.15, medium: 0.5, large: 0.75)
    }

    /// Goes by how far the printing leads the next best one.
    private func step(small: Double, medium: Double, large: Double) -> Double {
      if printingMargin < 0.25 { return small }
      return printingMargin < 0.5 ? medium : large
    }
  }
#endif
