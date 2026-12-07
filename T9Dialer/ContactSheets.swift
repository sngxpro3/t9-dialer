import Contacts
import ContactsUI
import SwiftUI

/// System "new contact" sheet with a phone number prefilled.
/// Used from Recents when the tapped number is unknown ("新建联系人").
/// The sheet is the system one: the user edits and saves, or cancels.
/// Either way `onDone` fires and the sheet dismisses.
struct NewContactSheet: UIViewControllerRepresentable {
    let phoneNumber: String
    let onDone: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        let contact = CNMutableContact()
        contact.phoneNumbers = [
            CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: phoneNumber))
        ]
        let viewController = CNContactViewController(forNewContact: contact)
        viewController.delegate = context.coordinator
        return UINavigationController(rootViewController: viewController)
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, CNContactViewControllerDelegate {
        let onDone: () -> Void

        init(onDone: @escaping () -> Void) { self.onDone = onDone }

        func contactViewController(_ viewController: CNContactViewController, didCompleteWith contact: CNContact?) {
            onDone()
        }
    }
}

/// System contact picker, then appends the number to the picked
/// contact and saves it ("添加到现有联系人"). The save goes through
/// the normal CNSaveRequest path with the Contacts permission the
/// user already granted; cancelling the picker just dismisses.
struct AddToExistingContactSheet: UIViewControllerRepresentable {
    let phoneNumber: String
    let onDone: () -> Void

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: CNContactPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(phoneNumber: phoneNumber, onDone: onDone) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let phoneNumber: String
        let onDone: () -> Void

        init(phoneNumber: String, onDone: @escaping () -> Void) {
            self.phoneNumber = phoneNumber
            self.onDone = onDone
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            let mutable = contact.mutableCopy() as! CNMutableContact
            mutable.phoneNumbers.append(
                CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: phoneNumber))
            )
            let request = CNSaveRequest()
            request.update(mutable)
            try? CNContactStore().execute(request)
            onDone()
        }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
            onDone()
        }
    }
}

/// System contact card for an EXISTING contact, opened by identifier.
///
/// Used by the dual-SIM guidance: after the user picks a specific line
/// （主号/副卡） for a contact, the system card is where they set that
/// contact's preferred line once, which is what `tel:` then respects.
/// The contact is fetched with `CNContactViewController`'s required
/// keys; if the fetch fails (e.g. the contact was deleted) the sheet
/// just shows an empty navigation controller and the parent's Done
/// button dismisses it.
struct SystemContactCardSheet: UIViewControllerRepresentable {
    let contactID: String

    func makeUIViewController(context: Context) -> UINavigationController {
        let store = CNContactStore()
        let keys = [CNContactViewController.descriptorForRequiredKeys()]
        if let contact = try? store.unifiedContact(withIdentifier: contactID, keysToFetch: keys) {
            return UINavigationController(rootViewController: CNContactViewController(for: contact))
        }
        return UINavigationController()
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}
}
