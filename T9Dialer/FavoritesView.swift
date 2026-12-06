import SwiftUI

/// Starred contacts for quick calling. Favorites are stored locally
/// (UserDefaults) and are added from a contact's detail page.
struct FavoritesView: View {
    @EnvironmentObject private var historyStore: CallHistoryStore

    var body: some View {
        NavigationStack {
            Group {
                if historyStore.favorites.isEmpty {
                    ContentUnavailableView(
                        "暂无个人收藏",
                        systemImage: "star",
                        description: Text("在通讯录里打开一个联系人，点星标就能把它加到这里，方便一键拨号。")
                    )
                } else {
                    List {
                        ForEach(historyStore.favorites) { favorite in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(favorite.name)
                                    Text(favorite.number)
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Button(action: {
                                    DialHelper.dial(number: favorite.number, name: favorite.name, history: historyStore)
                                }) {
                                    Image(systemName: "phone.fill")
                                        .foregroundColor(.green)
                                }
                                .buttonStyle(.borderless)
                            }
                            .swipeActions {
                                Button(role: .destructive) { historyStore.removeFavorite(favorite) } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("个人收藏")
        }
    }
}

#Preview {
    FavoritesView()
        .environmentObject(CallHistoryStore())
}
