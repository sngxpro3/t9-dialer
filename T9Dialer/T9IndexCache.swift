import Contacts
import Foundation

/// Persistent T9 index cache (v1.1.6).
///
/// Problem it solves: every launch used to walk the whole address book
/// and rebuild the T9 index before the app was usable — a 0.5–1s pause
/// on open. Now the built index is saved as JSON in Application
/// Support; on launch it is restored instantly, and a background task
/// diffs the address book against the cache, rebuilding entries only
/// for added/changed contacts and dropping removed ones.
///
/// The cache stores `T9Engine.IndexedContact` values directly (they
/// are Codable): each entry carries the contact, every digit form it
/// can be found by (full pinyin, initials sequences for subsequence
/// matching) and its phone numbers — everything matching needs, so a
/// restored index behaves exactly like a freshly built one. The file
/// never leaves the device, and it holds nothing the app did not
/// already read from the address book with permission.
enum T9IndexCache {

    /// Cache file format version. A file with any other version is
    /// treated as missing (first build), so a future format can
    /// migrate without crashing on old files.
    static let fileVersion = 1

    static let fileName = "t9-index-cache.json"

    // MARK: - File format

    struct CacheFile: Codable {
        let version: Int
        let entries: [T9Engine.IndexedContact]
    }

    /// Result of one launch's background sync, for the diagnostics page.
    struct SyncDelta: Equatable {
        /// True when there was no usable cache: the whole index was
        /// built from scratch this launch.
        let isFirstBuild: Bool
        /// How many contacts were added since the cache was saved.
        let addedContactCount: Int
        /// Display names of added contacts (first 5; the count above
        /// is exact).
        let addedContactNames: [String]
        /// Index entries created for added contacts this launch.
        let addedEntryCount: Int
        /// Contacts removed from the address book since the cache
        /// was saved.
        let removedCount: Int
        /// Contacts whose stored data changed (re-indexed this launch).
        let changedCount: Int
        /// Total index entries after this sync.
        let totalEntryCount: Int

        var hasChanges: Bool {
            isFirstBuild || addedContactCount > 0 || removedCount > 0 || changedCount > 0
        }
    }

    /// Added / removed / changed contacts between the cached index and
    /// a fresh address-book snapshot. Pure, so it is unit-testable
    /// without CNContactStore.
    struct Diff {
        /// Contacts in the fresh list that are not in the cache.
        let added: [AppContact]
        /// Cached contact identifiers that are no longer in the
        /// address book.
        let removedIDs: Set<String>
        /// Contacts whose identifier is cached but whose stored data
        /// (name fields or phone numbers) changed.
        let changed: [AppContact]
        /// Cached identifiers whose data is unchanged.
        let unchangedIDs: Set<String>

        var hasChanges: Bool { !added.isEmpty || !removedIDs.isEmpty || !changed.isEmpty }
    }

    // MARK: - Fingerprint

    /// A small fingerprint of everything that feeds a contact's index
    /// entry: every name field that `nameVariants()` reads, plus the
    /// sorted phone numbers. Two contacts with the same identifier and
    /// the same fingerprint produce the same index entry, so the cached
    /// entry can be reused untouched. Any edit — a renamed contact, a
    /// new nickname, a changed number — changes the fingerprint and
    /// triggers a rebuild of just that entry.
    static func fingerprint(for contact: AppContact) -> String {
        [
            contact.givenName, contact.familyName, contact.middleName,
            contact.nickname, contact.organisationName,
            contact.phoneticGivenName, contact.phoneticFamilyName,
            contact.phoneNumbers.sorted().joined(separator: ",")
        ].joined(separator: "\u{1F}")
    }

    // MARK: - Diff & merge

    /// Compare a cached index with a fresh address-book snapshot.
    static func diff(cached: [T9Engine.IndexedContact], fresh: [AppContact]) -> Diff {
        var cachedByID: [String: T9Engine.IndexedContact] = [:]
        for entry in cached { cachedByID[entry.contact.id] = entry }
        var added: [AppContact] = []
        var changed: [AppContact] = []
        var unchangedIDs: Set<String> = []
        for contact in fresh {
            guard let cachedEntry = cachedByID[contact.id] else {
                added.append(contact)
                continue
            }
            if fingerprint(for: contact) == fingerprint(for: cachedEntry.contact) {
                unchangedIDs.insert(contact.id)
            } else {
                changed.append(contact)
            }
        }
        let freshIDs = Set(fresh.map { $0.id })
        let removedIDs = Set(cachedByID.keys).subtracting(freshIDs)
        return Diff(added: added, removedIDs: removedIDs, changed: changed, unchangedIDs: unchangedIDs)
    }

    /// Merge cached entries with freshly built entries for added/changed
    /// contacts, in fresh address-book order. Order is the tie-breaker
    /// for equal-quality matches, so it must follow the current list,
    /// not the cache's. Removed contacts drop out because only ids in
    /// `fresh` are kept. Pure, so it is unit-testable.
    static func mergedIndex(cached: [T9Engine.IndexedContact], fresh: [AppContact], rebuilt: [T9Engine.IndexedContact]) -> [T9Engine.IndexedContact] {
        var byID: [String: T9Engine.IndexedContact] = [:]
        for entry in cached { byID[entry.contact.id] = entry }
        for entry in rebuilt { byID[entry.contact.id] = entry }
        return fresh.compactMap { byID[$0.id] }
    }

    // MARK: - Fetching (off the main thread)

    /// Fetch all contacts with phone numbers from the system address
    /// book. Nonisolated and creates its own CNContactStore, so it can
    /// run in a detached background task; CNContactStore is
    /// thread-safe. Same keys and filtering as the old in-place load:
    /// contacts with no phone number are skipped (they cannot be
    /// called, and T9 search exists for calling).
    /// Returns nil when the fetch itself fails — callers must then keep
    /// the cached index, never treat a failed fetch as "everyone was
    /// deleted".
    static func fetchContacts() -> [AppContact]? {
        let store = CNContactStore()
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
        } catch {
            return nil
        }
        return loaded
    }

    // MARK: - Persistence

    static var cacheURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(fileName)
    }

    /// Load the saved index, or nil when there is no file, it cannot
    /// be decoded, or it was written by another file version.
    static func load(from url: URL = cacheURL) -> [T9Engine.IndexedContact]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let file = try? JSONDecoder().decode(CacheFile.self, from: data) else { return nil }
        guard file.version == fileVersion else { return nil }
        return file.entries
    }

    /// Save the index atomically (a crash mid-write never leaves a
    /// half-written file). Creates the Application Support directory
    /// when it does not exist yet.
    static func save(_ entries: [T9Engine.IndexedContact], to url: URL = cacheURL) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(CacheFile(version: fileVersion, entries: entries)) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    /// Delete the saved index (used when Contacts permission is revoked:
    /// the user withdrew access, so the copy goes too).
    static func deleteCache() {
        try? FileManager.default.removeItem(at: cacheURL)
    }
}
