import Foundation

public enum Josa {
  public static func ro(_ word: String) -> String {
    if word.isEmpty { return word }
    return word + (needsEu(word) ? "으로" : "로")
  }

  private static let rieul: UInt32 = 8

  private static func needsEu(_ word: String) -> Bool {
    let letters = word.unicodeScalars.filter(isLetterOrDigit)
    guard let last = letters.last else { return false }
    if Hangul.isSyllable(last) {
      let jong = (last.value - 0xAC00) % 28
      return jong != 0 && jong != rieul
    }
    if last.properties.generalCategory == .decimalNumber {
      return "036".unicodeScalars.contains(last)
    }
    let lower = String(String.UnicodeScalarView(letters)).lowercased()
    return "mn".contains(String(last).lowercased()) || lower.hasSuffix("ng")
  }

  private static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.properties.generalCategory {
    case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber: true
    default: false
    }
  }
}
