import SwiftUI

/// Recents — calls placed from this app, with type, colour and actions.
///
/// iOS does not let a third-party app read the system call log, so
/// calls made from the native Phone app (or received calls) never
/// appear here. The model still has types and colours for them, so
/// they render correctly if such records ever exist:
///   - native outgoing   = green   （原生拨出）
///   - this-app outgoing = sky blue（本机拨出）
///   - incoming answered = default （来电）
///   - missed            = red     （未接）
/// That limitation is stated at the bottom of the list, so users are
/// not misled.
///
/// Tapping a row no longer redials directly:
///   - a number that matches a contact opens that contact's detail
///     sheet (name, avatar, numbers, call and message buttons);
///   - an unknown number offers "新建联系人" / "添加到现有联系人".
/// Redial stays one tap away: the call button on the row, and a
/// "拨打" swipe action. Times are shown in Chinese, Beijing time,
/// 年月日时分.
struct RecentsView: View {
    @EnvironmentObject private var historyStore: CallHistoryStore
    @EnvironmentObject private var contactStore: ContactStore
    @EnvironmentObject private var dualSIMStore: DualSIMStore

    /// Contact shown in the detail sheet (nil = no sheet).
    @State private var detailContact: AppContact?
    /// Number shown in the add-to-contacts flow (nil = no sheet).
    @State private var addNumber: String?
    @State private var showingAddChoice = false
    @State private var addMode: AddMode?

    /// Which system sheet to show for an unknown number.
    enum AddMode: String, Identifiable {
        case createNew
        case addToExisting
        var id: String { rawValue }
    }

    /// Sky blue （天蓝色） for calls dialled from this app.
    private static let skyBlue = Color(red: 0.45, green: 0.72, blue: 0.95)

    /// SwiftUI Color for a call-type tint token.
    private static func color(for tint: CallTint) -> Color {
        switch tint {
        case .green: return .green
        case .skyBlue: return skyBlue
        case .primary: return .primary
        case .red: return .red
        }
    }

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
                        Section {
                            ForEach(historyStore.records) { record in
                                row(for: record)
                            }
                            .onDelete { historyStore.deleteRecords(at: $0) }
                        } footer: {
                            Text("iOS 不向第三方 App 开放原生电话的通话记录，这里仅显示本 App 拨出的电话。“选卡”只是拨打时选择的意向，实际用哪张卡由系统决定。")
                        }
                    }
                }
            }
            .navigationTitle("最近通话")
            .toolbar {
                if !historyStore.records.isEmpty {
                    Button("清空", role: .destructive) { historyStore.clearRecords() }
                }
            }
            .sheet(item: $detailContact) { contact in
                NavigationStack {
                    ContactDetailView(contact: contact)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("完成") { detailContact = nil }
                            }
                        }
                }
            }
            .confirmationDialog("未知号码 \(addNumber ?? "")", isPresented: $showingAddChoice) {
                Button("新建联系人") { addMode = .createNew }
                Button("添加到现有联系人") { addMode = .addToExisting }
                Button("拨打") {
                    if let number = addNumber {
                        DialHelper.dial(number: number, name: nil, line: dualSIMStore.globalChoice, history: historyStore)
                    }
                }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: $addMode) { mode in
                switch mode {
                case .createNew:
                    NewContactSheet(phoneNumber: addNumber ?? "") { addMode = nil }
                case .addToExisting:
                    AddToExistingContactSheet(phoneNumber: addNumber ?? "") { addMode = nil }
                }
            }
        }
    }

    // MARK: - Row

    private func row(for record: CallRecord) -> some View {
        let contact = contactStore.contact(forNumber: record.number)
        return HStack(spacing: 12) {
            Image(systemName: record.type.iconName)
                .foregroundColor(Self.color(for: record.type.tint))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(contact?.displayName ?? record.displayName)
                    .foregroundColor(record.type == .missed ? .red : .primary)
                Text("\(CallTimeFormatter.string(from: record.date)) · \(record.type.label)\(record.selectedLine == .auto ? "" : " · 选卡：\(record.selectedLine.label)")")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button(action: {
                DialHelper.dial(number: record.number, name: record.name, line: record.selectedLine, history: historyStore)
            }) {
                Image(systemName: "phone.fill")
                    .foregroundColor(.green)
            }
            .buttonStyle(.borderless)
        }
        .contentShape(Rectangle())
        .onTapGesture { open(record: record, contact: contact) }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                historyStore.deleteRecord(record)
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                DialHelper.dial(number: record.number, name: record.name, line: record.selectedLine, history: historyStore)
            } label: {
                Label("拨打", systemImage: "phone.fill")
            }
            .tint(.green)
            Button {
                open(record: record, contact: contact)
            } label: {
                if contact != nil {
                    Label("详情", systemImage: "info.circle")
                } else {
                    Label("加入通讯录", systemImage: "person.crop.circle.badge.plus")
                }
            }
            .tint(.blue)
        }
    }

    /// What tapping a row does: known number -> contact detail sheet,
    /// unknown number -> the add-to-contacts choice.
    private func open(record: CallRecord, contact: AppContact?) {
        if let contact {
            detailContact = contact
        } else {
            addNumber = record.number
            showingAddChoice = true
        }
    }
}

#Preview {
    RecentsView()
        .environmentObject(CallHistoryStore())
        .environmentObject(ContactStore())
        .environmentObject(DualSIMStore())
}
