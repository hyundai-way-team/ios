import ContactsUI
import UIKit
import WayDomain

@MainActor
final class ContactPicker: NSObject, CNContactPickerDelegate {
  private var onPick: ((Contact) -> Void)?
  private var keepAlive: ContactPicker?

  func present(onPick: @escaping (Contact) -> Void) {
    guard let top = UIApplication.shared.phoneTopViewController else { return }
    self.onPick = onPick
    keepAlive = self
    let picker = CNContactPickerViewController()
    picker.delegate = self
    picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
    picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
    picker.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1")
    picker.predicateForSelectionOfProperty = NSPredicate(format: "key == %@", CNContactPhoneNumbersKey)
    top.present(picker, animated: true)
  }

  nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
    let phone = contact.phoneNumbers.first?.value.stringValue ?? ""
    let picked = Self.contact(contact, phone: phone)
    MainActor.assumeIsolated { finish(picked) }
  }

  nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect contactProperty: CNContactProperty) {
    guard let number = contactProperty.value as? CNPhoneNumber else { return }
    let picked = Self.contact(contactProperty.contact, phone: number.stringValue)
    MainActor.assumeIsolated { finish(picked) }
  }

  nonisolated func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
    MainActor.assumeIsolated { finish(nil) }
  }

  private func finish(_ picked: Contact?) {
    if let picked { onPick?(picked) }
    onPick = nil
    keepAlive = nil
  }

  nonisolated private static func contact(_ contact: CNContact, phone: String) -> Contact {
    let name = CNContactFormatter.string(from: contact, style: .fullName) ?? contact.givenName
    return Contact(id: contact.identifier, name: displayName(name), phone: phone)
  }

  nonisolated static func displayName(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    let letters = trimmed.unicodeScalars.filter { !$0.properties.isWhitespace }
    let hangulOnly = !letters.isEmpty && letters.allSatisfy { (0xAC00...0xD7A3).contains($0.value) }
    return hangulOnly ? String(String.UnicodeScalarView(letters)) : trimmed
  }
}
