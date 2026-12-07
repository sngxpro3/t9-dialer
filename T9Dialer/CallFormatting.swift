import Foundation

/// Call type of a Recents record, with the display colour, icon and
/// label Noah asked for.
///
/// iOS exposes NO public API for reading the native Phone app's call
/// history (no CallKit or other public API returns it; the system
/// call-history database is sandboxed away), so this app can only
/// ever CREATE `.thisAppOutgoing` records — calls dialled from this
/// app. The other three types exist in the model so they render
/// correctly if records of those types ever appear, and so their
/// colours are defined in exactly one place. Do NOT attempt private
/// APIs or private frameworks to read the system log.
///
/// Colours (as specified):
///   - native outgoing  = green
///   - this-app outgoing = sky blue （天蓝色）
///   - incoming answered = default text colour
///   - missed           = red
enum CallType: String, Codable, CaseIterable, Equatable {
    /// A call dialled from this app (tel: hand-off).
    case thisAppOutgoing
    /// A call dialled from the native Phone app.
    case nativeOutgoing
    /// An answered incoming call.
    case incoming
    /// A missed incoming call.
    case missed

    /// Chinese label shown next to the record.
    var label: String {
        switch self {
        case .thisAppOutgoing: return "本机拨出"
        case .nativeOutgoing: return "原生拨出"
        case .incoming: return "来电"
        case .missed: return "未接"
        }
    }

    /// SF Symbol for the direction of the call.
    var iconName: String {
        switch self {
        case .thisAppOutgoing, .nativeOutgoing: return "phone.arrow.up.right"
        case .incoming: return "phone.arrow.down.left"
        case .missed: return "phone.down.fill"
        }
    }

    /// Display tint, as a plain token so it is unit-testable without
    /// SwiftUI. Views map the token to a SwiftUI Color
    /// (`.skyBlue` -> a sky-blue colour).
    var tint: CallTint {
        switch self {
        case .thisAppOutgoing: return .skyBlue
        case .nativeOutgoing: return .green
        case .incoming: return .primary
        case .missed: return .red
        }
    }
}

/// The display tints used for call types. Kept separate from SwiftUI
/// so tests can assert the mapping without a UI.
enum CallTint: String, Equatable {
    case green
    case skyBlue
    case primary
    case red
}

/// Beijing-time, Chinese call-time formatting.
///
/// All call times in Recents are shown as e.g. "2026年12月7日 20:30":
/// Chinese locale, Asia/Shanghai time zone, 年月日时分.
enum CallTimeFormatter {
    static let beijingTimeZone = TimeZone(identifier: "Asia/Shanghai")!

    /// A fresh formatter per call (DateFormatter is not thread-safe).
    private static var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = beijingTimeZone
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter
    }

    static func string(from date: Date) -> String {
        formatter.string(from: date)
    }
}

/// Phone-number normalisation for matching a dialled number against a
/// contact's stored numbers.
///
/// Strips spaces, dashes, parentheses and the +86 / 0086 country
/// prefix, so "+86 138-0013-8000", "008613800138000" and
/// "13800138000" are all the same number. Two numbers also match
/// when one is a suffix of the other (a short dialled number such as
/// "8000" matches a stored "13800138000") — the same rule
/// ContactStore used before, so existing behaviour is preserved.
enum PhoneNumberNormalizer {
    static func normalizedDigits(_ number: String) -> String {
        var digits = number.filter { $0.isNumber }
        if digits.hasPrefix("0086") {
            digits = String(digits.dropFirst(4))
        } else if digits.hasPrefix("86"), digits.count == 13 {
            digits = String(digits.dropFirst(2))
        }
        return digits
    }

    static func matches(_ a: String, _ b: String) -> Bool {
        let x = normalizedDigits(a)
        let y = normalizedDigits(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y { return true }
        // Suffix match on the shorter side (at least 4 digits, so a
        // 3-digit input never matches by accident).
        let shorter = x.count < y.count ? x : y
        let longer = x.count < y.count ? y : x
        guard shorter.count >= 4 else { return false }
        return longer.hasSuffix(shorter)
    }
}
