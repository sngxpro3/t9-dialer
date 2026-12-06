import Foundation

/// Pure T9 matching logic. No UIKit, no Contacts framework, no I/O —
/// so it can be unit-tested without a device or permissions.
///
/// Mapping (standard telephone keypad):
///   2 = ABC   3 = DEF   4 = GHI   5 = JKL
///   6 = MNO   7 = PQRS  8 = TUV   9 = WXYZ
///   1, 0, *, # carry no letters.
///
/// Matching rules (substring, not prefix-only):
///   A digit query matches a contact when it appears ANYWHERE inside
///   any of the contact's precomputed digit forms:
///   - the full pinyin digits ("zhang san" -> "94264726")
///   - the initials digits ("zhang san" -> "97")
///   - any single word / syllable's digits ("san" -> "726")
///   - any contiguous run of syllable digits ("zhang san" -> "94264",
///     "726", "94264726")
///   - the same forms for the name in the opposite word order, so
///     "John Smith" matches both "57" (js) and "75" (sj), and both
///     "5646" (john) and "76484" (smith).
///   Because these digit forms only ever contain 2-9, a query containing
///   1, 0, * or # can never name-match; it can still match a phone number.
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

    // MARK: - Precomputed index

    /// A contact plus every digit form it can be found by, computed ONCE
    /// when contacts load. Filtering a keystroke then only does cheap
    /// `String.contains` checks on these short strings — no
    /// CFStringTransform, no pinyin conversion on the main thread.
    struct IndexedContact {
        let contact: AppContact
        /// Digit encodings of every name form (full, initials, per-word,
        /// per-syllable runs, both word orders). Only digits 2-9.
        let nameDigits: [String]
        /// Digits-only phone numbers, for substring matching.
        let phoneDigits: [String]

        func matches(digits: String) -> Bool {
            guard !digits.isEmpty else { return false }
            if phoneDigits.contains(where: { $0.contains(digits) }) { return true }
            return nameDigits.contains(where: { $0.contains(digits) })
        }
    }

    /// Build the search index for a contact list. Call once after loading
    /// contacts, not per keystroke.
    static func index(contacts: [AppContact]) -> [IndexedContact] {
        contacts.map { contact in
            IndexedContact(
                contact: contact,
                nameDigits: digitForms(for: contact),
                phoneDigits: contact.phoneNumbers.map { $0.filter { $0.isNumber } }
            )
        }
    }

    /// All name variants worth searching, as raw name strings.
    /// Given and family names are kept separate as well as combined, in
    /// both orders, so "John Smith" is findable as "john", "smith",
    /// "john smith" and "smith john". Phonetic names (already pinyin)
    /// are used when present: they beat CFStringTransform for
    /// polyphonic characters like 单 / 重.
    static func nameVariants(for contact: AppContact) -> [String] {
        let given = contact.givenName.trimmingCharacters(in: .whitespaces)
        let family = contact.familyName.trimmingCharacters(in: .whitespaces)
        let middle = contact.middleName.trimmingCharacters(in: .whitespaces)
        let nickname = contact.nickname.trimmingCharacters(in: .whitespaces)
        let organisation = contact.organisationName.trimmingCharacters(in: .whitespaces)
        // Phonetic names are pinyin supplied by the system; fall back to
        // the display names when the contact has none.
        let phoneticGiven = contact.phoneticGivenName.trimmingCharacters(in: .whitespaces)
        let phoneticFamily = contact.phoneticFamilyName.trimmingCharacters(in: .whitespaces)
        let pGiven = phoneticGiven.isEmpty ? given : phoneticGiven
        let pFamily = phoneticFamily.isEmpty ? family : phoneticFamily

        var variants: [String] = []
        func add(_ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !variants.contains(trimmed) else { return }
            variants.append(trimmed)
        }
        add("\(family) \(given)")
        add("\(given) \(family)")
        add(given)
        add(family)
        add(middle)
        add("\(family) \(middle) \(given)")
        add("\(pFamily) \(pGiven)")
        add("\(pGiven) \(pFamily)")
        add(pGiven)
        add(pFamily)
        add(nickname)
        add(organisation)
        add(contact.fullName)
        return variants
    }

    /// Digit forms for one raw name string: full digits, initials digits,
    /// per-word digits, and every contiguous run of syllable digits, for
    /// the words in both orders.
    /// "zhang san" -> ["94264726", "97", "94264", "726", ...]
    static func digitForms(for name: String) -> [String] {
        let words = latinisedName(name)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        return digitForms(forWords: words) + digitForms(forWords: Array(words.reversed()))
    }

    /// Digit forms for one contact, across all its name variants.
    static func digitForms(for contact: AppContact) -> [String] {
        var forms: [String] = []
        for variant in nameVariants(for: contact) {
            for form in digitForms(for: variant) where !forms.contains(form) {
                forms.append(form)
            }
        }
        return forms
    }

    /// Digit forms for an ordered list of words (one syllable each for
    /// Chinese names, one word each for Western names).
    private static func digitForms(forWords words: [String]) -> [String] {
        let wordDigits = words.map { encodeLetters($0) }.filter { !$0.isEmpty }
        guard !wordDigits.isEmpty else { return [] }
        var forms: [String] = []
        func add(_ form: String) {
            guard !form.isEmpty, !forms.contains(form) else { return }
            forms.append(form)
        }
        // Full digits and initials digits.
        add(wordDigits.joined())
        add(encodeLetters(words.compactMap { $0.first }.map(String.init).joined()))
        // Every contiguous run of syllable digits: single syllables,
        // pairs, triples, ... up to the whole name.
        for start in wordDigits.indices {
            var run = ""
            for end in start..<wordDigits.endIndex {
                run += wordDigits[end]
                add(run)
            }
        }
        return forms
    }

    // MARK: - Matching

    /// Does this digit string match the name? Substring matching against
    /// every digit form, so typing digits for the 2nd/3rd syllable, the
    /// family name alone, or initials in the middle all find the contact.
    /// "726" finds 张三, "426" finds 张三, "76484" finds John Smith.
    static func nameMatches(name: String, digits: String) -> Bool {
        guard !digits.isEmpty, digits.allSatisfy({ $0.isNumber }) else { return false }
        return digitForms(for: name).contains { $0.contains(digits) }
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
        return digitForms(for: contact).contains { $0.contains(digits) }
    }

    /// Contacts whose name or number matches the typed digits, in the
    /// order the contacts were supplied (callers may sort first).
    /// Builds the index on the fly; prefer `filter(index:digits:)` with
    /// a precomputed index in hot paths such as the dial pad.
    static func filter(contacts: [AppContact], digits: String) -> [AppContact] {
        guard !digits.isEmpty else { return [] }
        return filter(index: index(contacts: contacts), digits: digits)
    }

    /// Fast path: filter a precomputed index. Only cheap substring
    /// checks run here, so this is safe to call on every keystroke.
    static func filter(index: [IndexedContact], digits: String) -> [AppContact] {
        guard !digits.isEmpty else { return [] }
        return index.filter { $0.matches(digits: digits) }.map { $0.contact }
    }
}
