import SwiftUI

/// Dial pad + live T9 contact search.
///
/// Typing digits does two things at once, as in a classic T9 dialer:
///  - the digits are the number to call (press the green Call button), and
///  - the same digits are a T9 query over contact names and numbers,
///    shown in the list below the pad. Tapping a match fills in that
///    contact's phone number.
struct DialPadView: View {
    @EnvironmentObject private var contactStore: ContactStore
    @EnvironmentObject private var historyStore: CallHistoryStore

    @State private var digits: String = ""
    /// Set when a long-press on 0 has already produced "+": the tap that
    /// fires when the finger lifts must not then append a "0".
    @State private var suppressNextZeroTap = false
    /// Shows the version & diagnostics sheet when the version label
    /// under the keypad is tapped.
    @State private var showingDiagnostics = false

    /// Digits the T9 engine can use: 0-9 only (letters come from the keys).
    private var t9Digits: String { digits.filter { $0.isNumber } }

    /// Matches from the precomputed search index: only cheap substring
    /// checks run per keystroke, so typing stays instant. Falls back to
    /// filtering the raw contacts while the index is still building.
    private var matches: [AppContact] {
        let index = contactStore.searchIndex
        let results: [AppContact]
        if index.count == contactStore.contacts.count {
            results = T9Engine.filter(index: index, digits: t9Digits)
        } else {
            results = T9Engine.filter(contacts: contactStore.contacts, digits: t9Digits)
        }
        return Array(results.prefix(20))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Number display + delete.
                HStack {
                    Spacer()
                    Text(digits.isEmpty ? " " : digits)
                        .font(.system(size: 36, weight: .light))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Spacer()
                    Button(action: { if !digits.isEmpty { digits.removeLast() } }) {
                        Image(systemName: "delete.left.fill")
                            .font(.title2)
                            .foregroundColor(.secondary)
                    }
                    .disabled(digits.isEmpty)
                    .opacity(digits.isEmpty ? 0 : 1)
                    .frame(width: 44)
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)

                // T9 results, shown only while there is a query.
                if !t9Digits.isEmpty {
                    List(matches) { contact in
                        Button {
                            digits = contact.primaryNumber ?? digits
                        } label: {
                            HStack(spacing: 12) {
                                ContactAvatarView(contact: contact, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(contact.displayName)
                                        .foregroundColor(.primary)
                                    Text(contact.primaryNumber ?? "")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Image(systemName: "phone.fill")
                                    .foregroundColor(.green)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .frame(maxHeight: 220)
                } else {
                    Spacer()
                }

                // Keypad.
                VStack(spacing: 12) {
                    ForEach(keyRows, id: \.self) { row in
                        HStack(spacing: 28) {
                            ForEach(row, id: \.digit) { key in
                                DialPadKey(digit: key.digit, letters: key.letters) {
                                    appendDigit(key.digit)
                                } onLongPress: {
                                    longPressDigit(key.digit)
                                }
                            }
                        }
                    }

                    // Call / clear row.
                    HStack(spacing: 28) {
                        Spacer().frame(width: 76)
                        Button(action: call) {
                            Image(systemName: "phone.fill")
                                .font(.title2)
                                .foregroundColor(.white)
                                .frame(width: 76, height: 76)
                                .background(DialHelper.isCallableNumber(digits) ? Color.green : Color.gray)
                                .clipShape(Circle())
                        }
                        .disabled(!DialHelper.isCallableNumber(digits))
                        Button(action: { digits = "" }) {
                            Text("清除")
                                .font(.subheadline)
                                .frame(width: 76, height: 76)
                        }
                        .disabled(digits.isEmpty)
                    }
                }
                .padding(.bottom, 12)

                // Version label — read from the installed build at
                // runtime, never hardcoded. Tapping it opens the
                // version & diagnostics sheet.
                Button(action: { showingDiagnostics = true }) {
                    Text(AppVersion.displayString())
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .padding(.bottom, 8)
            }
            .navigationTitle("拨号")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingDiagnostics) {
                DiagnosticsView()
            }
            .task {
                // Request Contacts access the first time the dial pad appears,
                // so T9 search works without visiting the Contacts tab.
                if contactStore.contacts.isEmpty {
                    await contactStore.requestAccessAndLoad()
                }
            }
        }
    }

    // MARK: - Actions

    private func appendDigit(_ digit: String) {
        if digit == "0", suppressNextZeroTap {
            suppressNextZeroTap = false
            return
        }
        digits.append(digit)
    }

    /// Long-press 0 inserts "+" (international prefix), as in the native dialer.
    private func longPressDigit(_ digit: String) {
        if digit == "0", !digits.hasPrefix("+") {
            suppressNextZeroTap = true
            digits = "+" + digits
        }
    }

    private func call() {
        guard DialHelper.isCallableNumber(digits) else { return }
        let name = contactStore.name(for: digits)
        DialHelper.dial(number: digits, name: name, history: historyStore)
        // NOTE: iOS will show its own "Call …?" confirmation alert here.
        // That is expected Apple behaviour for tel:// hand-off, not a bug.
    }

    // MARK: - Keypad layout

    struct Key: Hashable {
        let digit: String
        let letters: String
    }

    private let keyRows: [[Key]] = [
        [Key(digit: "1", letters: ""), Key(digit: "2", letters: "ABC"), Key(digit: "3", letters: "DEF")],
        [Key(digit: "4", letters: "GHI"), Key(digit: "5", letters: "JKL"), Key(digit: "6", letters: "MNO")],
        [Key(digit: "7", letters: "PQRS"), Key(digit: "8", letters: "TUV"), Key(digit: "9", letters: "WXYZ")],
        [Key(digit: "*", letters: ""), Key(digit: "0", letters: "+"), Key(digit: "#", letters: "")]
    ]
}

/// One round dial-pad key. Takes plain strings so it does not depend on
/// DialPadView's nested Key type.
private struct DialPadKey: View {
    let digit: String
    let letters: String
    let onTap: () -> Void
    let onLongPress: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                Text(digit)
                    .font(.system(size: 32, weight: .light))
                if !letters.isEmpty {
                    Text(letters)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: 76, height: 76)
            .background(Color(.systemGray6))
            .clipShape(Circle())
        }
        .buttonStyle(.plain)
        // Long-press is a plain gesture on the button, NOT a
        // simultaneousGesture(LongPressGesture): the simultaneous form
        // made the system wait out the long-press timeout before it
        // recognised a tap, so every key felt ~0.5s late. With this,
        // taps fire immediately and a 0.5s hold still triggers onLongPress.
        .onLongPressGesture(minimumDuration: 0.5) { onLongPress() }
    }
}

/// Version & diagnostics sheet, opened by tapping the version label
/// under the dial pad. It shows the installed build, how many contacts
/// were loaded and indexed, a live self-test for 李小龙 /
/// 建投李小龙经理 (including each name's initials digit sequence and
/// whether the subsequence check passes), and — for each of those
/// names — whether the contact is actually in the loaded address book
/// and what the T9 index holds for it. It also has a manual name
/// input that shows the digit spellings of any name typed in, and a
/// disclaimer at the end. If 595 still fails on a device, this sheet
/// shows whether the cause is the wrong build, a missing contact, or
/// the matching itself.
private struct DiagnosticsView: View {
    @EnvironmentObject private var contactStore: ContactStore
    @Environment(\.dismiss) private var dismiss

    /// Name typed into the manual input below; the digit spellings
    /// update live as the user types.
    @State private var manualName: String = ""

    /// Digit spellings of the manually entered name, or nil while the
    /// field is empty. Computed from the existing T9Engine pipelines.
    private var manualSpellings: (fullPinyin: String, fullInitials: String, partialInitials: [String])? {
        let trimmed = manualName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return T9Engine.manualEntryDigits(for: trimmed)
    }

    private let samples: [(name: String, digits: String)] = [
        ("李小龙", "595"),
        ("建投李小龙经理", "595"),
        ("建投李小龙经理", "5859555"),
    ]

    /// One row per name for the contact check (a name appears once,
    /// with the query that should find it).
    private let contactChecks: [(name: String, digits: String)] = [
        ("李小龙", "595"),
        ("建投李小龙经理", "595"),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section("版本") {
                    Text("App 版本：\(AppVersion.displayString())")
                    Text("版本号：\(AppVersion.shortVersion())")
                    Text("构建号：\(AppVersion.buildNumber())")
                }
                Section("通讯录") {
                    Text("已加载联系人：\(contactStore.contacts.count) 个")
                    Text("T9 索引条目：\(contactStore.searchIndex.count) 条")
                    Text("索引完整：\(contactStore.searchIndex.count == contactStore.contacts.count ? "是" : "否（正在建立中）")")
                    Text("索引来源：\(contactStore.indexRestoredFromCache ? "本地缓存（打开即用）" : "本次新建")")
                    if let error = contactStore.loadError {
                        Text("加载提示：\(error)")
                    }
                    // What this launch's background sync did: the cache
                    // is restored instantly on open, then the address
                    // book is re-read in the background and only
                    // added/changed entries are rebuilt.
                    if let delta = contactStore.lastSyncDelta {
                        if delta.isFirstBuild {
                            Text("本次同步：首次建立索引，共 \(delta.totalEntryCount) 条")
                            Text("本次新增索引条目：\(delta.addedEntryCount) 条")
                        } else if delta.hasChanges {
                            Text("本次新增联系人：\(delta.addedContactCount) 个\(addedNamesSuffix(for: delta))")
                            Text("本次新增索引条目：\(delta.addedEntryCount) 条")
                            if delta.removedCount > 0 {
                                Text("本次移除联系人：\(delta.removedCount) 个")
                            }
                            if delta.changedCount > 0 {
                                Text("本次更新联系人：\(delta.changedCount) 个")
                            }
                        } else {
                            Text("本次无新增联系人")
                            Text("本次新增索引条目：0")
                        }
                    } else {
                        Text("本次同步：进行中…")
                    }
                }
                Section("自测：T9 首字母") {
                    ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(sample.name)：拨 \(sample.digits)")
                                .font(.headline)
                            Text("拼音：\(T9Engine.latinisedName(sample.name))")
                            Text("首字母：\(T9Engine.pinyinForms(for: sample.name).initials)")
                            Text("首字母数字：\(T9Engine.initialsDigits(for: sample.name))")
                            Text("子序列匹配 \(sample.digits)：\(T9Engine.isSubsequence(sample.digits, of: T9Engine.initialsDigits(for: sample.name)) ? "是 ✓" : "否 ✗")")
                            Text("匹配 \(sample.digits)：\(T9Engine.nameMatches(name: sample.name, digits: sample.digits) ? "是 ✓" : "否 ✗")")
                        }
                        .padding(.vertical, 2)
                    }
                }
                Section("联系人核查") {
                    ForEach(contactChecks, id: \.name) { sample in
                        contactCheckRow(for: sample)
                    }
                }
                Section("手动输入姓名") {
                    TextField("输入姓名，如：李小龙", text: $manualName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if let spellings = manualSpellings {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("全拼数字：\(spellings.fullPinyin.isEmpty ? "—" : spellings.fullPinyin)")
                            Text("全部首字母数字：\(spellings.fullInitials.isEmpty ? "—" : spellings.fullInitials)")
                            if spellings.partialInitials.isEmpty {
                                Text("部分首字母数字：—")
                            } else {
                                Text("部分首字母数字：\(spellings.partialInitials.joined(separator: "、"))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    } else {
                        Text("输入姓名后，这里会实时显示对应的数字拼写方案：全拼数字、全部首字母数字和部分首字母数字。")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
                Section("免责声明") {
                    Text("本 App 仅为公众号“少年歌行pro”自用测试版本；是否使用由您自行决定，因使用本 App 产生的任何后果，作者不承担任何责任。")
                    Text("本 App 遵循 MIT License 开源协议：任何人可以自由使用、修改和再分发，允许进行二次开发。")
                    Link("GitHub 仓库：github.com/sngxpro3/t9-dialer", destination: URL(string: "https://github.com/sngxpro3/t9-dialer")!)
                }
                Section {
                    Text("如果拨 595 找不到李小龙或建投李小龙经理，请把这一页截屏发给我，并告诉我上面显示的版本号。")
                }
            }
            .navigationTitle("版本与诊断")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    /// "（张三、李四 等 8 人）" suffix for the added-contacts delta
    /// row: the first few names, plus the exact count when more were
    /// added than are listed.
    private func addedNamesSuffix(for delta: T9IndexCache.SyncDelta) -> String {
        guard !delta.addedContactNames.isEmpty else { return "" }
        let names = delta.addedContactNames.joined(separator: "、")
        let more = delta.addedContactCount > delta.addedContactNames.count
            ? " 等 \(delta.addedContactCount) 人" : ""
        return "（\(names)\(more)）"
    }

    @ViewBuilder
    private func contactCheckRow(for sample: (name: String, digits: String)) -> some View {
        let found = contactStore.contacts.filter { $0.displayName.contains(sample.name) }
        if found.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(sample.name).font(.headline)
                Text("通讯录中未找到 \(sample.name)").foregroundColor(.red)
            }
            .padding(.vertical, 2)
        } else {
            ForEach(found) { contact in
                let indexed = contactStore.searchIndex.first { $0.contact.id == contact.id }
                VStack(alignment: .leading, spacing: 4) {
                    Text(contact.displayName).font(.headline)
                    Text("电话：\(contact.primaryNumber ?? "无")")
                    Text("姓：\(contact.familyName)　名：\(contact.givenName)")
                    if !contact.middleName.isEmpty {
                        Text("中间名：\(contact.middleName)")
                    }
                    if !contact.nickname.isEmpty {
                        Text("昵称：\(contact.nickname)")
                    }
                    if !contact.phoneticFamilyName.isEmpty || !contact.phoneticGivenName.isEmpty {
                        Text("注音：\(contact.phoneticFamilyName) \(contact.phoneticGivenName)")
                    }
                    Text("索引匹配 \(sample.digits)：\(indexed?.matchesName(digits: sample.digits) == true ? "是 ✓" : "否 ✗")")
                    if let forms = indexed?.nameDigits, !forms.isEmpty {
                        Text("拼音数字形式（前 12 个）：\(forms.prefix(12).joined(separator: "、"))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text("未建立索引（可能正在建立中）").foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

#Preview {
    DialPadView()
        .environmentObject(ContactStore())
        .environmentObject(CallHistoryStore())
}
