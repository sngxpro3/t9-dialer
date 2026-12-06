import SwiftUI

/// Contact list (from CNContactStore) with search, detail, call and favorite.
struct ContactsView: View {
    @EnvironmentObject private var contactStore: ContactStore
    @EnvironmentObject private var historyStore: CallHistoryStore

    @State private var searchText = ""

    private var filtered: [AppContact] {
        guard !searchText.isEmpty else { return contactStore.contacts }
        let query = searchText.lowercased()
        let digits = searchText.filter { $0.isNumber }
        // Pure-digit query: use the precomputed T9 index (substring +
        // per-syllable matching), falling back while it is still building.
        if !digits.isEmpty, digits.count == searchText.count {
            let index = contactStore.searchIndex
            if index.count == contactStore.contacts.count {
                return T9Engine.filter(index: index, digits: digits)
            }
            return T9Engine.filter(contacts: contactStore.contacts, digits: digits)
        }
        return contactStore.contacts.filter {
            $0.displayName.lowercased().contains(query)
                || (!$0.nickname.isEmpty && $0.nickname.lowercased().contains(query))
                || (!$0.organisationName.isEmpty && $0.organisationName.lowercased().contains(query))
                || $0.phoneNumbers.contains { $0.contains(searchText) }
                || (!digits.isEmpty && T9Engine.nameMatches(name: $0.fullName, digits: digits))
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if contactStore.authorizationStatus == .denied || contactStore.authorizationStatus == .restricted {
                    ContentUnavailableView(
                        "需要通讯录权限",
                        systemImage: "person.crop.circle.badge.exclamationmark",
                        description: Text("请在“设置 > T9 拨号 > 通讯录”中开启权限，才能查看和搜索联系人。")
                    )
                } else if let error = contactStore.loadError {
                    ContentUnavailableView("无法读取通讯录", systemImage: "exclamationmark.triangle", description: Text(error))
                } else if contactStore.contacts.isEmpty {
                    ContentUnavailableView("没有联系人", systemImage: "person.crop.circle", description: Text("通讯录为空，或尚未授权。"))
                } else {
                    List(filtered) { contact in
                        NavigationLink(destination: ContactDetailView(contact: contact)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(contact.displayName)
                                Text(contact.primaryNumber ?? "")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("通讯录")
            .searchable(text: $searchText, prompt: "搜索姓名、拼音或号码")
            .task {
                if contactStore.contacts.isEmpty {
                    await contactStore.requestAccessAndLoad()
                }
            }
            .refreshable {
                contactStore.loadContacts()
            }
        }
    }
}

/// One contact: all numbers, call and favorite actions.
struct ContactDetailView: View {
    let contact: AppContact
    @EnvironmentObject private var contactStore: ContactStore
    @EnvironmentObject private var historyStore: CallHistoryStore

    var body: some View {
        List {
            Section {
                HStack {
                    Text(String(contact.displayName.prefix(1)))
                        .font(.largeTitle)
                        .frame(width: 64, height: 64)
                        .background(Color(.systemGray5))
                        .clipShape(Circle())
                    Text(contact.displayName)
                        .font(.title2)
                }
            }
            Section("电话") {
                ForEach(contact.phoneNumbers, id: \.self) { number in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(number)
                            Text(historyStore.isFavorite(contactID: contact.id, number: number) ? "已收藏" : "")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                        Spacer()
                        Button(action: { historyStore.toggleFavorite(contact: contact, number: number) }) {
                            Image(systemName: historyStore.isFavorite(contactID: contact.id, number: number) ? "star.fill" : "star")
                                .foregroundColor(.orange)
                        }
                        .buttonStyle(.borderless)
                        Button(action: {
                            DialHelper.dial(number: number, name: contact.displayName, history: historyStore)
                        }) {
                            Image(systemName: "phone.fill")
                                .foregroundColor(.green)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .navigationTitle(contact.displayName)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    ContactsView()
        .environmentObject(ContactStore())
        .environmentObject(CallHistoryStore())
}
