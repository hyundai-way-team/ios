public struct Contact: Hashable, Codable, Sendable {
  public let id: String
  public let name: String
  public let phone: String

  public init(id: String, name: String, phone: String) {
    self.id = id
    self.name = name
    self.phone = phone
  }

  public var callName: String { CallNames.of(name) }

  public var maskedPhone: String { PhoneNumbers.mask(phone) }

  public var displayPhone: String { PhoneNumbers.display(phone) }

  public var displayMaskedPhone: String { PhoneNumbers.displayMasked(phone) }
}

public enum CallNames {
  public static func of(_ name: String) -> String {
    let scalars = Array(name.unicodeScalars)
    guard scalars.count == 3, scalars.allSatisfy(Hangul.isSyllable) else { return name }
    var rest = String.UnicodeScalarView()
    rest.append(contentsOf: scalars.dropFirst())
    return String(rest)
  }
}

public enum PhoneNumbers {
  public static func display(_ phone: String) -> String {
    let d = digits(phone)
    let area = d.starts(with: Array("02")) ? 2 : 3
    let rest = d.count - area
    guard (7...8).contains(rest) else { return String(d) }
    let mid = rest - 4
    return "\(String(d.prefix(area))) - \(String(d[area..<(area + mid)])) - \(String(d.suffix(4)))"
  }

  public static func displayMasked(_ phone: String) -> String {
    let d = digits(phone)
    let area = d.starts(with: Array("02")) ? 2 : 3
    guard (7...8).contains(d.count - area) else { return "****" + String(d.suffix(4)) }
    return "\(String(d.prefix(area))) - **** - \(String(d.suffix(4)))"
  }

  public static func mask(_ phone: String) -> String {
    let d = digits(phone)
    if d.count < 9 { return "****" + String(d.suffix(4)) }
    return "\(String(d.prefix(3)))-****-\(String(d.suffix(4)))"
  }

  public static func digits(_ phone: String) -> [Character] {
    phone.unicodeScalars.filter { $0.properties.generalCategory == .decimalNumber }.map(Character.init)
  }
}

enum Hangul {
  static func isSyllable(_ scalar: Unicode.Scalar) -> Bool { (0xAC00...0xD7A3).contains(scalar.value) }
}
