import Foundation
import UIKit

// MARK: - AppContact
/// A lightweight, UI-friendly view of a CNContact.
/// We deliberately do not store CNContact objects in views: they are
/// expensive to keep around and awkward to pass between SwiftUI views.
struct AppContact: Identifiable, Hashable, Equatable, Codable {
    let id: String          // CNContact.identifier
    let givenName: String
    let familyName: String
    let phoneNumbers: [String]
    /// Extra name forms used for T9 search. All default to "" so
    /// existing call sites that only know given/family names keep working.
    let nickname: String
    let organisationName: String
    let middleName: String
    /// Pinyin supplied by the system (CNContact phonetic names). When
    /// present these beat CFStringTransform for polyphonic characters.
    let phoneticGivenName: String
    let phoneticFamilyName: String

    init(id: String, givenName: String, familyName: String, phoneNumbers: [String],
         nickname: String = "", organisationName: String = "", middleName: String = "",
         phoneticGivenName: String = "", phoneticFamilyName: String = "") {
        self.id = id
        self.givenName = givenName
        self.familyName = familyName
        self.phoneNumbers = phoneNumbers
        self.nickname = nickname
        self.organisationName = organisationName
        self.middleName = middleName
        self.phoneticGivenName = phoneticGivenName
        self.phoneticFamilyName = phoneticFamilyName
    }

    var fullName: String {
        let name = "\(familyName)\(givenName)".trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { return name }
        // Fall back to "given family" order for Western names.
        return "\(givenName) \(familyName)".trimmingCharacters(in: .whitespaces)
    }

    /// Display name, falling back to the first number when there is no name.
    var displayName: String {
        fullName.isEmpty ? (phoneNumbers.first ?? "未知联系人") : fullName
    }

    var primaryNumber: String? { phoneNumbers.first }
}

// MARK: - CallRecord
/// One call made from *this* app.
///
/// iOS does not let a third-party app read the system call log, so this
/// is the only call history we can show: calls the user placed through
/// this app. That is an Apple platform limitation, not a missing feature.
struct CallRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let number: String
    let name: String?       // Resolved at call time; may be nil for unknown numbers.
    let date: Date
    let isOutgoing: Bool    // Always true in this version: we can only place calls.

    init(id: UUID = UUID(), number: String, name: String?, date: Date = Date(), isOutgoing: Bool = true) {
        self.id = id
        self.number = number
        self.name = name
        self.date = date
        self.isOutgoing = isOutgoing
    }

    var displayName: String { name?.isEmpty == false ? name! : number }
}

// MARK: - FavoriteContact
struct FavoriteContact: Identifiable, Codable, Hashable, Equatable {
    let id: String          // CNContact.identifier (or "manual:<number>" for typed numbers)
    let name: String
    let number: String
}

// MARK: - DialHelper
/// Shared dialling behaviour used by every tab.
///
/// Dialling is a hand-off, not a direct call:
///  1. The number is recorded in this app's own recents first, so the
///     call is visible in Recents even though iOS never tells us about it.
///  2. The app opens a `tel://` URL. iOS then shows its own confirmation
///     alert ("Call 138…?") and the native Phone app places the call.
///     That alert is expected Apple behaviour on iOS 10.3+ — it is not a
///     bug in this app, and there is no public API to skip it for a
///     non-default-dialer app.
enum DialHelper {
    @MainActor
    static func dial(number: String, name: String? = nil, history: CallHistoryStore? = nil) {
        let cleaned = number
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .filter { "+0123456789*#".contains($0) }
        guard !cleaned.isEmpty else { return }
        history?.addRecord(number: cleaned, name: name)
        guard let url = URL(string: "tel://\(cleaned)") else { return }
        #if canImport(UIKit)
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
        #endif
    }

    /// The digits a user actually typed on the dial pad are not always a
    /// phone number (they may be a T9 query). Call this only with a
    /// resolved number — a tapped contact's number, or digits the user
    /// has confirmed by pressing Call.
    static func isCallableNumber(_ digits: String) -> Bool {
        let cleaned = digits.filter { "+0123456789*#".contains($0) }
        return cleaned.count >= 3
    }
}

// MARK: - AppVersion
/// The version of the installed build, read from the app bundle at
/// runtime (never hardcoded), so the version shown on screen always
/// matches the build actually installed. The dial pad shows it under
/// the keypad; tapping it opens the version & diagnostics sheet.
enum AppVersion {
    /// e.g. "v1.1.6 (6)" from CFBundleShortVersionString "1.1.6" and
    /// CFBundleVersion "6".
    static func displayString(bundle: Bundle = .main) -> String {
        format(shortVersion: shortVersion(bundle: bundle),
               build: buildNumber(bundle: bundle))
    }

    static func shortVersion(bundle: Bundle = .main) -> String {
        bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    static func buildNumber(bundle: Bundle = .main) -> String {
        bundle.infoDictionary?["CFBundleVersion"] as? String ?? "?"
    }

    /// Formatting only, for tests: the bundle-based version above just
    /// reads the two values and formats them with this.
    static func format(shortVersion: String, build: String) -> String {
        "v\(shortVersion) (\(build))"
    }
}
