import ContactsUI
import UIKit
import WayDomain

@MainActor
final class ContactPicker: NSObject, CNContactPickerDelegate {
  private var onPick: ((Contact) -> Void)?
  private var keepAlive: ContactPicker?

  func present(onPick: @escaping (Contact) -> Void) {
    guard let top = UIApplication.shared.topViewController else { return }
    self.onPick = onPick
    keepAlive = self
    let picker = CNContactPickerViewController()
    picker.delegate = self
    picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
    picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
    top.present(picker, animated: true)
  }

  nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
    let name = CNContactFormatter.string(from: contact, style: .fullName) ?? contact.givenName
    let phone = contact.phoneNumbers.first?.value.stringValue ?? ""
    let picked = Contact(id: contact.identifier, name: name.replacingOccurrences(of: " ", with: ""), phone: phone)
    MainActor.assumeIsolated {
      onPick?(picked)
      onPick = nil
      keepAlive = nil
    }
  }

  nonisolated func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
    MainActor.assumeIsolated {
      onPick = nil
      keepAlive = nil
    }
  }
}
