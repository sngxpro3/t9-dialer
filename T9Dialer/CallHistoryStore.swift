import Foundation

/// Local storage for this app's own recents and favorites.
///
/// Recents are persisted as JSON in the app's Documents folder; favorites
/// live in UserDefaults. Nothing leaves the device, and nothing here
/// reads the system call log — iOS does not allow that.
@MainActor
final class CallHistoryStore: ObservableObject {
    @Published private(set) var records: [CallRecord] = []
    @Published private(set) var favorites: [FavoriteContact] = []

    private static let recentsFileName = "t9-recents.json"
    private static let favoritesKey = "t9-dialer-favorites"
    private static let maxRecords = 100

    init() {
        records = Self.loadRecords()
        favorites = Self.loadFavorites()
    }

    // MARK: - Recents

    func addRecord(number: String, name: String?, type: CallType = .thisAppOutgoing, line: LineChoice = .auto) {
        let record = CallRecord(number: number, name: name, type: type, selectedLine: line)
        records.insert(record, at: 0)
        if records.count > Self.maxRecords {
            records = Array(records.prefix(Self.maxRecords))
        }
        saveRecords()
    }

    func deleteRecord(_ record: CallRecord) {
        records.removeAll { $0.id == record.id }
        saveRecords()
    }

    func deleteRecords(at offsets: IndexSet) {
        records.remove(atOffsets: offsets)
        saveRecords()
    }

    func clearRecords() {
        records = []
        saveRecords()
    }

    // MARK: - Favorites

    func isFavorite(contactID: String, number: String) -> Bool {
        favorites.contains { $0.id == contactID && $0.number == number }
    }

    func toggleFavorite(contact: AppContact, number: String) {
        if isFavorite(contactID: contact.id, number: number) {
            favorites.removeAll { $0.id == contact.id && $0.number == number }
        } else {
            favorites.append(FavoriteContact(id: contact.id, name: contact.displayName, number: number))
        }
        saveFavorites()
    }

    func removeFavorite(_ favorite: FavoriteContact) {
        favorites.removeAll { $0 == favorite }
        saveFavorites()
    }

    // MARK: - Persistence

    private static var recentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(recentsFileName)
    }

    private static func loadRecords() -> [CallRecord] {
        guard let data = try? Data(contentsOf: recentsURL) else { return [] }
        let decoded = try? JSONDecoder().decode([CallRecord].self, from: data)
        return (decoded ?? []).sorted { $0.date > $1.date }
    }

    private func saveRecords() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: Self.recentsURL, options: [.atomic])
    }

    private static func loadFavorites() -> [FavoriteContact] {
        guard let data = UserDefaults.standard.data(forKey: favoritesKey) else { return [] }
        return (try? JSONDecoder().decode([FavoriteContact].self, from: data)) ?? []
    }

    private func saveFavorites() {
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        UserDefaults.standard.set(data, forKey: Self.favoritesKey)
    }
}
