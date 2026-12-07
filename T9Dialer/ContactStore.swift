import Contacts
import Foundation

/// Loads the device contacts (with the user's permission) and exposes
/// them to the SwiftUI views. Contacts are read-only here: this app
/// never creates, edits or deletes contacts.
///
/// Launch behaviour (v1.1.6): the T9 index built on a previous launch
/// is saved as JSON in Application Support and restored instantly in
/// `init`, so the dial pad is searchable at once with no rebuild
/// delay. A background task then fetches the current address book,
/// diffs it against the cache, and rebuilds entries only for
/// added/changed contacts (dropping removed ones). `lastSyncDelta`
/// records what that sync did, for the diagnostics page.
@MainActor
final class ContactStore: ObservableObject {
    @Published private(set) var contacts: [AppContact] = []
    /// Precomputed T9 search index. On launch this is the restored
    /// cache (when one exists); the background sync replaces it with
    /// the merged index. Filtering the dial pad reads this; it never
    /// re-runs pinyin conversion per keystroke.
    @Published private(set) var searchIndex: [T9Engine.IndexedContact] = []
    @Published private(set) var authorizationStatus: CNAuthorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
    @Published private(set) var loadError: String?
    /// Result of this launch's background index sync (nil until the
    /// first sync runs). Shown on the diagnostics page.
    @Published private(set) var lastSyncDelta: T9IndexCache.SyncDelta?
    /// True when the index currently shown was restored from the local
    /// cache on launch (before the background sync ran).
    @Published private(set) var indexRestoredFromCache = false

    private let store = CNContactStore()
    private var cachedEntries: [T9Engine.IndexedContact] = []
    private var hadCachedIndex = false
    private var syncInFlight = false

    init() {
        // Restore the saved index synchronously: the file is small (a
        // few hundred short entries) and this is what makes the second
        // launch instant — the dial pad can search before the address
        // book is even re-read.
        if let restored = T9IndexCache.load() {
            cachedEntries = restored
            contacts = restored.map { $0.contact }
            searchIndex = restored
            indexRestoredFromCache = true
            hadCachedIndex = true
        }
    }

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
    /// The cached index (if any) was already published from `init`, so
    /// this only starts the background sync: fetch the address book off
    /// the main thread, diff it against the cache, rebuild entries only
    /// for added/changed contacts, and publish the merged result.
    /// Nothing here blocks the UI: the dial pad stays usable on the
    /// cached index while the sync runs.
    func loadContacts() {
        authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
        guard authorizationStatus == .authorized else {
            // Permission was revoked: stop showing cached contacts —
            // the user withdrew access — and drop the saved index too.
            if authorizationStatus == .denied || authorizationStatus == .restricted {
                contacts = []
                searchIndex = []
                cachedEntries = []
                indexRestoredFromCache = false
                T9IndexCache.deleteCache()
            }
            return
        }
        guard !syncInFlight else { return }
        syncInFlight = true
        let cached = cachedEntries
        let hadCache = hadCachedIndex
        Task.detached(priority: .userInitiated) { [weak self] in
            // Fetch + diff + rebuild happen off the main thread; only
            // the publish step touches MainActor state.
            guard let fresh = T9IndexCache.fetchContacts() else {
                // Fetch failed (e.g. access changed mid-flight): keep
                // the cached index and try again on the next load.
                await MainActor.run { [weak self] in self?.syncInFlight = false }
                return
            }
            let plan = T9IndexCache.diff(cached: cached, fresh: fresh)
            let rebuilt = T9Engine.index(contacts: plan.added + plan.changed)
            let merged = T9IndexCache.mergedIndex(cached: cached, fresh: fresh, rebuilt: rebuilt)
            let delta = T9IndexCache.SyncDelta(
                isFirstBuild: !hadCache,
                addedContactCount: plan.added.count,
                addedContactNames: Array(plan.added.prefix(5).map { $0.displayName }),
                addedEntryCount: plan.added.count,
                removedCount: plan.removedIDs.count,
                changedCount: plan.changed.count,
                totalEntryCount: merged.count
            )
            if plan.hasChanges || !hadCache {
                T9IndexCache.save(merged)
            }
            await MainActor.run { [weak self] in
                self?.applySync(fresh: fresh, merged: merged, delta: delta)
            }
        }
    }

    /// Publish a finished background sync: current contacts, merged
    /// index, and this launch's delta for the diagnostics page.
    private func applySync(fresh: [AppContact], merged: [T9Engine.IndexedContact], delta: T9IndexCache.SyncDelta) {
        contacts = fresh
        searchIndex = merged
        cachedEntries = merged
        hadCachedIndex = true
        lastSyncDelta = delta
        loadError = nil
        syncInFlight = false
    }

    /// Best-effort name lookup for a dialled number (for Recents display).
    func name(for number: String) -> String? {
        contact(forNumber: number)?.displayName
    }

    /// The contact for a dialled number, if the number is in the
    /// address book. Used by Recents to decide the tap behaviour:
    /// known number -> contact detail, unknown -> add to contacts.
    func contact(forNumber number: String) -> AppContact? {
        findAppContact(in: contacts, forNumber: number)
    }

    func contact(for identifier: String) -> AppContact? {
        contacts.first { $0.id == identifier }
    }
}

/// Find the contact whose number matches `number` (same number in a
/// different format still matches: +86 prefix, spaces and dashes are
/// ignored). A free function — not a member of the @MainActor
/// ContactStore — so it is callable from unit tests without actor
/// isolation issues.
func findAppContact(in contacts: [AppContact], forNumber number: String) -> AppContact? {
    contacts.first { contact in
        contact.phoneNumbers.contains { PhoneNumberNormalizer.matches($0, number) }
    }
}
