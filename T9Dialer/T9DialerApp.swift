import SwiftUI

@main
struct T9DialerApp: App {
    @StateObject private var contactStore = ContactStore()
    @StateObject private var historyStore = CallHistoryStore()
    @StateObject private var dualSIMStore = DualSIMStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(contactStore)
                .environmentObject(historyStore)
                .environmentObject(dualSIMStore)
                .task {
                    // Load contacts on launch if permission was already granted;
                    // otherwise the Contacts tab prompts when it first appears.
                    contactStore.loadContacts()
                }
        }
    }
}
