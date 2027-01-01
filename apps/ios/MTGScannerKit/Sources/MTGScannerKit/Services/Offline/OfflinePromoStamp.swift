#if DEBUG
  import Foundation

  /// Finds the boxed "FNM" stamp behind the rules text of Friday Night Magic promos from late 2003 to early 2011.
  /// They are foils of ordinary cards, and otherwise only the tiny copyright line tells them apart.
  enum OfflinePromoStamp {
    /// On published pictures all 90 promos scored 0.66 or more, and 1,067 other printings of the same cards 0.40 or
    /// less. Turned, cropped, blurred or with other contrast, the others reached 0.444.
    static let seen = 0.45
    /// Matches below this pick the promo but leave it unsure, because the others came so close.
    static let clear = 0.5
    static let width = 81
    static let height = 36

    /// The searched part of a 315 by 440 card. It leaves the stamp eight pixels of play on every side.
    private static let cardSize = (width: 315.0, height: 440.0)
    private static let area = (left: 55, top: 270, width: 206, height: 117)
    private static let blurRadius = 14

    /// The best match from 0 to 1, or nil for a sideways crop.
    static func score(_ card: OfflinePixels) throws -> Double? {
      guard card.width <= card.height else { return nil }
      let region = try card.region([
        Double(area.left) / cardSize.width, Double(area.top) / cardSize.height,
        Double(area.left + area.width) / cardSize.width, Double(area.top + area.height) / cardSize.height
      ])
      let shapes = try OfflineGrayImage(region, width: area.width, height: area.height)
        .removingThinDarkLines(size: 5).removingShading(radius: blurRadius).halved()
      // Foil can make the stamp lighter or darker than the paper.
      return max(shapes.bestMatch(light), shapes.bestMatch(dark))
    }

    private static let light = OfflineGrayImage(values: template.map(Float.init), width: width, height: height)
    private static let dark = OfflineGrayImage(values: template.map { -Float($0) }, width: width, height: height)

    /// The average of the published stamps after the same steps, as 81 by 36 gray values.
    static let template = [UInt8](Data(base64Encoded: encodedTemplate) ?? Data())
    private static let encodedTemplate = """
      0f3/5aecmKGdoKOlopycmZeWmp+anqaqq6ibkIFgVltsent+eXNsa25+e4GFiIKCfIKDgntyWFNSV1lVVVJTU1RRTU5aWldPUFdcbN78+69kxPL4\
      vFdLQjs9REU9NjIzLy0sKisrLTY1NjQtKCkrLzU6PD9QT0Q+OTQsJSgrKiIfIikmKiouNT45OTEvLjAuKywqKSouLS4pKi83Stb2+atdwvP2rko9\
      MisrMDErIRweGxsZFRUWGiYhIR8YFBYYHiQqKy49QTYwLCYbFRYaGhEPExgWGx4kKismJyIiICEgHR4eHB0iISIcGCApPc74+KRZuvj4pEAxJB0g\
      JyolGxUVFBUTDQ4RFB8aGRcSDQ4SFxwdHyMuMi4qJCIWExEVEwsIDxIOEhcfJSEdHBoaGBkcGxwcGRofICMWDxgkOL7y8pdTtPn1nDoqHhohNj1D\
      RTEmISAZFhosLC4mJCEiICEpLishICUmJyIhIUw7N0FGLCQsPENFTFZuYikeGxcTFB9XkZyblpabrJs1EhcnO8H19ZpUufbxoDspHRpNs8PGxLqv\
      rKinq6its7etkYeYrLS8wa9aMCsoJx8fJqe6t7SrmpumsLK3v8nRv0gjHBkZHUCzwsjOz8/S0r9SFxgsQ8b4+KBVvvTxpj4rHxldxtnZ2tjMysbH\
      y8vP1dbJqqSwzNPW2NavSzkwLCEiMrrLy8bAsa61u7vBzNXaznYiGRYbI2a9w83W19bY2spmHx4uRsr39JxWxPrvmT0sISFpzd3e39/X1dLU1tjc\
      29nIq6i5z9bX2dnOh0c1LCQkQcLS1dDFtrG2vL/FztPY0qIlFxQXIITBxs/W1tba28x1HR8rQsf5951ZwfvvkjEjHSFryNnc29nTzMzO0NHR1s++\
      oZ+yyc/Q0tHTumUsIRwdPsDQ0cm2pqKrtLe+x8zQzbY2EAwOHKjHys7Qz9DU08h4FxomP8n6+59Ywf/xkiYYExtwxNfY1tLHraSnsK6ssayZhYWr\
      w8fIycrNxJQtFhAQLLnJyb6mlZKeqa60ur/Dw7dJCQYHJK/BwcbGxsfMzMZ1FhsnPsH6/J9YvPvwliUVDxNswtbWz8e1TCkoLCwmJikhIDGevcDB\
      wMHBvaxbEAMFH6/AwLOdjIiSnaOqsLS4ubFfAgABSrC1sLS2vcDHysVpHiEuQqn0/ZxYrvXxnScTCQpSwtPQyL2nOBEQExYODQ4MDB6Xtry6uLi3\
      tbCTHQAAC5ixsqmRgHyHk5mhqK6xsKtpAAAAW6ukkpGdtL7EysJgIiQvQqHw/ZtVqfT1pCsVCAZJvM/MxbunNQsJCw8LCQgGChaMtb2+uLKvr7Gn\
      cwYAAXemqqOPfXmEkJacoqetrauMGwgIiKyaeniOtsHHy8NeHh4rPKb0/p5Uq//6pzQdCwVIuc7Mxr6tPRYUGBwaFRAOEhqPuMHAtKenq66smjkR\
      Em6fpJ6QeneDkZWWlZumq6ycTyoqk6qedHGJtsHGyMNbHhwmN574/6JSov/+pTkgDwdKu83Mx7+xcmVrcnN0dEshISORv8XBr5uao6uspoVWUnab\
      oJqOdXOCk5eRfICSo6qohm1rl6aaameHtr/Gyr5AGhskNJr1/aJQpP//qTwlFA5LvMzMx8S8sba/yMnHwncwKi6SyMS+rY+KlqqurKGLgoqanpiP\
      dnaGl5uQaWyDoaqumoN+nqKAGRtetsHJzLowDxQhMp/0/6VTnf/7qDslEAk8rsfRzcrGxMjR2uDbynkxLDGJysjCrW9dZJ6trqyimZeampWJcHOH\
      l5yOUVFtn6yzsqujqqBfAAROtcTNz7gxDRIiNqD0/6damvf3qDgfCwUpoMPR0c3IxcTK1eDawnUtLDJ6y8/IsFAxLnakrbCspqCal5KEcXeOnZ+L\
      LClEl6u0vL62sZ4zAABEscbR0rs9CQ4fM53w+ZZbmfTzlkAiDQcim8LT08rBqo+EjZeZj18uKjFnydXNsEQtJzuFpa6wraaemJOEdn+WoJ+GFQ8Z\
      iam2wMS8tJ0YAABGs8nT1MRLDBIkOZ7w9JFhnPXyjj8jEQslpMrT0ce3WDU6Rk1KQz4uLTNiyNrTrkQwKCxQnq6ztKyjnJOCe4adqaaIBgAAc6y9\
      xcnBuJsSAABqvNDX2clSEBUnPqLw8JJgovfzjT4oFxMpps7Vzr+vSS40QUZFQT81ND5t0+PbtEg2LSw1hrK8wLexqZuBgI6rtLGSDAIAabTI0tXL\
      wZgNAAiRydnj5NRdFhorQaz4/aVYqfr3pkIvJCIzqtbb1cS4TjE4QEVAOz42OEN13evkxE85LyosWq7Fy8W+tKFUV361wcClGQ0KUL3T3N/YzIkO\
      BxOf1OPt7+BpHyExRLz6+r5Ts/j1xE43JyM0sN/k4NPHWEJDQkhFQEM+Q0x95PHszVpCNy8qM4DC0szEuJ06PXC8y8y6LhYSN7rY5ebg0VwUECK3\
      3+329uVrJic3SMj9/8lNt/r70VI3JSE1vebr6uPOVkRHSFBNSEtJUFiH6vjy12RIPTUqLkioztDIvJZAQXXG0dDBQBkVH5DY6uvk0lEfGyiw4fD5\
      +eJnIyM0Q8P9/9BMsvj811Y7KSVE0ezx7+nVWURJTFJWWFtZW2GM6/Xy5IxHPjgwMDpjwNPMvphNTn7M1dLHTiEbIVjT8PPnvEMrKDGk4fL59+Fp\
      IyIuPrb8/95Qo/b72lpAMi1Nze3x8OzVWUZLVVhdYGFbWV6Kz8/Q3K5HPjcyNDlIlMrJwap6dpLK1tXHUSQdHzSw5O3emkEzMDma2urw7dNfIiAp\
      N6n4/+JTnvT311tCMi1Fu+Dn5+POVENIUlRVWl1YVVt9pJuftI5LQDw3NDhEYJ2tm4h2bH21wL6zSSgfIS5kkp2XYj0rKS9elqKnppY7ISAsOJ3z\
      /+JUlOzx1VpBKyMpVnqBd2ZeQT9CRUpPVFdUUlNdW1laXFdKQj45NztCTUg/Ny8rKS1ASU1JQTIlJiwyOj06NjAjHRwjLDxGRDsnGh4rOJbv+d1Q\
      iunpzV0+KCAhMjY6OjIxMDQ7O0JITlJPS0lJR0dITEpEQEBAP0RIRkAzKSQiISMpMjg6OjEpJykrMjU1LywiGhccJDI8OzMrISUwPIzs99lTgeXp\
      0GNFKyIgMTM3NC8xMTc4OkBFSk5NS0hEQEFFS0hCQEBFRkxLQzwzKycnJiUrLi4zODUzMzMxNzo6NTElHRwiKzY/PzcwKi82Q4vs+thVgubv1mdJ\
      MygoMzk9QDs6Ojw8QkhKSk9RT09LRkZKTkxGSEdNTlNPSEI7NTEwMTI2ODM4Q0VERklAQkNEQEE1LC85PkJITEM7NTlASZDt+9tdhuH233NWPzI1\
      QUdLUU1NS0hHUVVUUlZZWF9gVlNVWlVQUVFWVllXU1NNSEZCPz9DSUhRY2loYmJYWl1bVFNLRElXYFhaW1VMRktSW6n1+9djmev97KqXi4F7fIGR\
      l5yqs7a3ubaxsbS7wcrUzsq+vLy9uba0tK+xucrNzM/Gsq2xv8jU2t7d2tra3+Pj1tXQzdPj6uTd08O+vsPJ3fP//9Vlm/D68+vi3tjX3N7g2t3r\
      7e3p6Obi5ujq6uro5eTk5efn5eXl4tza3+bn5ujp5uXn6evv8vDu7/L3+vv7+vrz8vb6/Pn59e/s6OTo8/7+7clekePm6u3l4dra3ePn6evv7Onj\
      4+Pk4+Di5+Te2NfY1dPY3d3f3t/b3uDe2t7f4uTh4ubr7OPf4eLm6+3u7u7t7u/s6ujo6efk4ePo7vXlqJZVc4uKoLeurLSvrbC1vb7CvLy8wMPI\
      xsHAxcC2q6GMeXeAkI6QiYR/goWSlZ2prq+yrrCyrKGXg3FqbHx6d3RubmxuaWdveXZycHNzdntoSklJ
      """
  }

  extension OfflineCatalogRow {
    /// Later promos carry other pictures. Split cards have a letter after the number.
    var hasPromoStamp: Bool {
      guard let number = Int(collectorNumber.prefix(while: \.isNumber)) else { return false }
      switch set {
      case "f03": return (8...12).contains(number)
      case "f04", "f05", "f06", "f07", "f08", "f09", "f10": return true
      case "f11": return number <= 3
      default: return false
      }
    }
  }
#endif
