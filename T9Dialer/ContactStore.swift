import Contacts
import Foundation

/// Loads the device contacts (with the user's permission) and exposes
/// them to the SwiftUI views. Contacts are read-only here: this app
/// never creates, edits or deletes contacts.
@MainActor
final class ContactStore: ObservableObject {
    @Published private(set) var contacts: [AppContact] = []
    /// Precomputed T9 search index, built once after contacts load.
    /// Filtering the dial pad reads this; it never re-runs pinyin
    /// conversion per keystroke.
    @Published private(set) var searchIndex: [T9Engine.IndexedContact] = []
    @Published private(set) var authorizationStatus: CNAuthorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
    @Published private(set) var loadError: String?

    private let store = CNContactStore()

    /// Ask for Contacts permission, then load. Safe to call repeatedly:
    /// if access is already decided, it just (re)loads.
    func requestAccessAndLoad() async {
        do {
            let granted = try await store.requestAccess(for: .contacts)
            authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
            guard granted else {
                loadError = "未获得通讯录权限，请在“设置 > T9 拨号 > 通讯录”中开启。"
                return
            }
            loadError = nil
            loadContacts()
        } catch {
            loadError = "请求通讯录权限失败：\(error.localizedDescription)"
        }
    }

    /// Load contacts without prompting (used when permission is already granted).
    func loadContacts() {
        authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
        guard authorizationStatus == .authorized else { return }
        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactMiddleNameKey as CNKeyDescriptor,
            CNContactNicknameKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactPhoneticGivenNameKey as CNKeyDescriptor,
            CNContactPhoneticFamilyNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        request.sortOrder = .userDefault
        var loaded: [AppContact] = []
        do {
            try store.enumerateContacts(with: request) { cnContact, _ in
                let numbers = cnContact.phoneNumbers
                    .map { $0.value.stringValue }
                    .filter { !$0.isEmpty }
                guard !numbers.isEmpty else { return }
                loaded.append(AppContact(
                    id: cnContact.identifier,
                    givenName: cnContact.givenName,
                    familyName: cnContact.familyName,
                    phoneNumbers: numbers,
                    nickname: cnContact.nickname,
                    organisationName: cnContact.organizationName,
                    middleName: cnContact.middleName,
                    phoneticGivenName: cnContact.phoneticGivenName,
                    phoneticFamilyName: cnContact.phoneticFamilyName
                ))
            }
            contacts = loaded
            loadError = nil
            rebuildSearchIndex()
        } catch {
            loadError = "读取通讯录失败：\(error.localizedDescription)"
        }
    }

    /// Build the T9 search index off the main thread, then publish it.
    /// The heavy pinyin work happens once per load, never per keystroke.
    /// The detached task only captures the (Sendable) contacts snapshot;
    /// publishing goes through MainActor.run, so no MainActor-isolated
    /// state is captured across the task boundary.
    private func rebuildSearchIndex() {
        let snapshot = contacts
        Task.detached(priority: .userInitiated) {
            let built = T9Engine.index(contacts: snapshot)
            await MainActor.run { [weak self] in
                self?.searchIndex = built
            }
        }
    }

    /// Best-effort name lookup for a dialled number (for Recents display).
    func name(for number: String) -> String? {
        let wanted = number.filter { $0.isNumber }
        guard !wanted.isEmpty else { return nil }
        for contact in contacts {
            for phone in contact.phoneNumbers where phone.filter({ $0.isNumber }).hasSuffix(wanted.suffix(7)) {
                return contact.displayName
            }
        }
        return nil
    }

    func contact(for identifier: String) -> AppContact? {
        contacts.first { $0.id == identifier }
    }
}
