import Foundation

/// Pure T9 matching logic. No UIKit, no Contacts framework, no I/O —
/// so it can be unit-tested without a device or permissions.
///
/// Mapping (standard telephone keypad):
///   2 = ABC   3 = DEF   4 = GHI   5 = JKL
///   6 = MNO   7 = PQRS  8 = TUV   9 = WXYZ
///   1, 0, *, # carry no letters.
enum T9Engine {

    static let digitToLetters: [Character: String] = [
        "2": "abc", "3": "def", "4": "ghi", "5": "jkl",
        "6": "mno", "7": "pqrs", "8": "tuv", "9": "wxyz"
    ]

    private static let letterToDigit: [Character: Character] = {
        var map: [Character: Character] = [:]
        for (digit, letters) in digitToLetters {
            for letter in letters { map[letter] = digit }
        }
        return map
    }()

    // MARK: - Pinyin

    /// Returns the latinised form of a name: Chinese characters become
    /// pinyin, everything else is kept as-is, diacritics are stripped.
    /// Example: "张三" -> "zhang san", "李小龙" -> "li xiao long",
    /// "John Smith" -> "john smith".
    static func latinisedName(_ name: String) -> String {
        let mutable = NSMutableString(string: name)
        // Chinese -> pinyin with tone marks, e.g. "张三" -> "zhāng sān".
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        // Strip tone marks / diacritics: "zhāng sān" -> "zhang san".
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        return (mutable as String).lowercased()
    }

    /// Full pinyin without spaces, and the initials of each word.
    /// "张三" -> (full: "zhangsan", initials: "zs")
    /// "John Smith" -> (full: "johnsmith", initials: "js")
    static func pinyinForms(for name: String) -> (full: String, initials: String) {
        let latin = latinisedName(name)
        let words = latin
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let full = words.joined()
        let initials = words.compactMap { $0.first }.map(String.init).joined()
        return (full, initials)
    }

    /// Encode a string of letters to its T9 digit sequence.
    /// Letters with no key (and all non-letters) are skipped.
    /// "zhang" -> "94264", "li" -> "54".
    static func encodeLetters(_ text: String) -> String {
        String(text.lowercased().compactMap { letterToDigit[$0] })
    }

    // MARK: - Matching

    /// Does this digit string match the contact's name?
    /// Matches when the digits are a prefix of the digit-encoded full
    /// pinyin, a prefix of the encoded initials, or a prefix of any
    /// single word's encoded form. Typing more digits narrows the match,
    /// which is the behaviour users expect from a T9 dial pad.
    static func nameMatches(name: String, digits: String) -> Bool {
        guard !digits.isEmpty, digits.allSatisfy({ $0.isNumber }) else { return false }
        let (full, initials) = pinyinForms(for: name)
        if encodeLetters(full).hasPrefix(digits) { return true }
        if encodeLetters(initials).hasPrefix(digits) { return true }
        let words = latinisedName(name)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        for word in words where encodeLetters(word).hasPrefix(digits) { return true }
        return false
    }

    /// Does this digit string match the phone number?
    /// A substring match (not just a prefix) so typing the last four
    /// digits of a number also finds it, as in the native Phone app.
    static func numberMatches(number: String, digits: String) -> Bool {
        guard !digits.isEmpty else { return false }
        let cleanedNumber = number.filter { $0.isNumber }
        return cleanedNumber.contains(digits)
    }

    static func matches(contact: AppContact, digits: String) -> Bool {
        guard !digits.isEmpty else { return false }
        // Digits "1", "0", "*", "#" carry no letters, so a name match is
        // impossible for them; a number match is still possible.
        if contact.phoneNumbers.contains(where: { numberMatches(number: $0, digits: digits) }) {
            return true
        }
        return nameMatches(name: contact.fullName, digits: digits)
    }

    /// Contacts whose name or number matches the typed digits, in the
    /// order the contacts were supplied (callers may sort first).
    static func filter(contacts: [AppContact], digits: String) -> [AppContact] {
        guard !digits.isEmpty else { return [] }
        return contacts.filter { matches(contact: $0, digits: digits) }
    }
}
