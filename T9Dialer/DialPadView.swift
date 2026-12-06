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
                            HStack {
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
            }
            .navigationTitle("拨号")
            .navigationBarTitleDisplayMode(.inline)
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

#Preview {
    DialPadView()
        .environmentObject(ContactStore())
        .environmentObject(CallHistoryStore())
}
