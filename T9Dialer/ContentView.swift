import SwiftUI

/// The four tabs, mirroring the native Phone app's structure:
/// Dial Pad / Contacts / Recents / Favorites.
struct ContentView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            DialPadView()
                .tabItem { Label("拨号", systemImage: "circle.grid.3x3.fill") }
                .tag(0)

            ContactsView()
                .tabItem { Label("通讯录", systemImage: "person.crop.circle.fill") }
                .tag(1)

            RecentsView()
                .tabItem { Label("最近通话", systemImage: "clock.fill") }
                .tag(2)

            FavoritesView()
                .tabItem { Label("个人收藏", systemImage: "star.fill") }
                .tag(3)
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(ContactStore())
        .environmentObject(CallHistoryStore())
}
