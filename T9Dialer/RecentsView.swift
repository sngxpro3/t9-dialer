import SwiftUI

/// Recents — only calls placed from this app.
///
/// iOS does not let a third-party app read the system call log, so calls
/// made from the native Phone app (or received calls) never appear here.
/// That is stated in the UI so users are not misled.
struct RecentsView: View {
    @EnvironmentObject private var historyStore: CallHistoryStore
    @EnvironmentObject private var contactStore: ContactStore

    var body: some View {
        NavigationStack {
            Group {
                if historyStore.records.isEmpty {
                    ContentUnavailableView(
                        "暂无最近通话",
                        systemImage: "clock",
                        description: Text("这里只显示你用本 App 拨出的电话。iOS 不允许第三方 App 读取系统通话记录。")
                    )
                } else {
                    List {
                        ForEach(historyStore.records) { record in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(record.displayName)
                                    Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Image(systemName: "phone.arrow.up.right")
                                    .foregroundColor(.secondary)
                                Button(action: {
                                    DialHelper.dial(number: record.number, name: record.name, history: historyStore)
                                }) {
                                    Image(systemName: "phone.fill")
                                        .foregroundColor(.green)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        .onDelete { historyStore.deleteRecords(at: $0) }
                    }
                }
            }
            .navigationTitle("最近通话")
            .toolbar {
                if !historyStore.records.isEmpty {
                    Button("清空", role: .destructive) { historyStore.clearRecords() }
                }
            }
        }
    }
}

#Preview {
    RecentsView()
        .environmentObject(CallHistoryStore())
        .environmentObject(ContactStore())
}
