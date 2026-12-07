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
///   - the initials digits of the whole name and of every contiguous
///     run of syllables ("zhang san" -> "97"; 侯梦雨 -> "469", and
///     "69" for 梦雨 alone, "95" for 小龙 in 李小龙)
///   - any single word / syllable's digits ("san" -> "726")
///   - any contiguous run of syllable digits ("zhang san" -> "94264",
///     "726", "94264726")
///   - the direct initials digits, computed straight from the raw
///     characters without relying on pinyin word-splitting
///     (侯梦雨 -> "469", 李小龙 -> "595").
///   - the same forms for the name in the opposite word order, so
///     "John Smith" matches both "57" (js) and "75" (sj), and both
///     "5646" (john) and "76484" (smith).
///   - the initials as a SUBSEQUENCE (v1.1.4): the query's digits
///     appear IN ORDER inside the name's canonical initials digit
///     sequence, gaps allowed. "建投李小龙经理" -> initials
///     "5859555", so "595", "555", "55" and "895" all find it, and
///     "49" finds 侯梦雨 ("469"). Subsequence matching is what makes
///     initials search work for long stored names (unit, title, ...),
///     where the person is only part of the name.
///   Because these digit forms only ever contain 2-9, a query containing
///   1, 0, * or # can never name-match; it can still match a phone number.
///
///   Ranking (within name matches): exact full-initials first, then
///   initials prefix, then initials contiguous substring, then
///   initials subsequence (fewer skipped characters and an earlier
///   start first), then other name forms (full pinyin, per-syllable
///   runs) — and only then number-only matches.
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
    ///
    /// Each CJK character is transliterated ON ITS OWN, so every
    /// character becomes its own pinyin syllable. Transliterating the
    /// whole string at once merges a multi-syllable given name into one
    /// token — 梦雨 becomes "mengyu" — which collapses the initials
    /// (侯梦雨 -> "hm" instead of "hmy") and makes 469 unfindable.
    /// Non-CJK runs (Latin words, digits) are transliterated as a run,
    /// so "John Smith" and accented Latin text are unaffected.
    static func latinisedName(_ name: String) -> String {
        var tokens: [String] = []
        var run = ""
        func flushRun() {
            guard !run.isEmpty else { return }
            tokens.append(contentsOf: splitWords(transliterate(run)))
            run = ""
        }
        for character in name {
            if character.unicodeScalars.first.map(isCJK) == true {
                flushRun()
                tokens.append(contentsOf: splitWords(transliterate(String(character))))
            } else {
                run.append(character)
            }
        }
        flushRun()
        return tokens.joined(separator: " ").lowercased()
    }

    /// Chinese -> Latin with tone marks, then strip tone marks /
    /// diacritics: "zhāng" -> "zhang", "mèng" -> "meng".
    private static func transliterate(_ text: String) -> String {
        let mutable = NSMutableString(string: text)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        return mutable as String
    }

    private static func splitWords(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// True for CJK ideographs: Unified Ideographs (U+3400–U+9FFF),
    /// Extensions B–H (U+20000–U+3134F), and Compatibility Ideographs
    /// (U+F900–U+FAFF, U+2F800–U+2FA1F).
    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x3400...0x9FFF).contains(v)
            || (0x20000...0x3134F).contains(v)
            || (0xF900...0xFAFF).contains(v)
            || (0x2F800...0x2FA1F).contains(v)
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

    // MARK: - Pinyin syllable segmentation

    /// Standard pinyin syllables (tone marks stripped, so lü -> "lu"
    /// and nüe -> "nue"). Used to split a merged pinyin run such as
    /// "mengyu" or "houmengyu" — which is how a phonetic name with no
    /// spaces, or pinyin typed as one word, arrives — back into
    /// syllables, so its initials can be found.
    static let pinyinSyllables: Set<String> = [
        "a", "ai", "an", "ang", "ao",
        "ba", "bai", "ban", "bang", "bao", "bei", "ben", "beng", "bi", "bian", "biao", "bie", "bin", "bing", "bo", "bu",
        "ca", "cai", "can", "cang", "cao", "ce", "cen", "ceng", "cha", "chai", "chan", "chang", "chao", "che", "chen", "cheng", "chi", "chong", "chou", "chu", "chua", "chuai", "chuan", "chuang", "chui", "chun", "chuo", "ci", "cong", "cou", "cu", "cuan", "cui", "cun", "cuo",
        "da", "dai", "dan", "dang", "dao", "de", "dei", "deng", "di", "dia", "dian", "diao", "die", "ding", "diu", "dong", "dou", "du", "duan", "dui", "dun", "duo",
        "e", "ei", "en", "eng", "er",
        "fa", "fan", "fang", "fei", "fen", "feng", "fo", "fou", "fu",
        "ga", "gai", "gan", "gang", "gao", "ge", "gei", "gen", "geng", "gong", "gou", "gu", "gua", "guai", "guan", "guang", "gui", "gun", "guo",
        "ha", "hai", "han", "hang", "hao", "he", "hei", "hen", "heng", "hong", "hou", "hu", "hua", "huai", "huan", "huang", "hui", "hun", "huo",
        "ji", "jia", "jian", "jiang", "jiao", "jie", "jin", "jing", "jiong", "jiu", "ju", "juan", "jue", "jun",
        "ka", "kai", "kan", "kang", "kao", "ke", "kei", "ken", "keng", "kong", "kou", "ku", "kua", "kuai", "kuan", "kuang", "kui", "kun", "kuo",
        "la", "lai", "lan", "lang", "lao", "le", "lei", "leng", "li", "lia", "lian", "liang", "liao", "lie", "lin", "ling", "liu", "long", "lou", "lu", "luan", "lun", "luo", "lue",
        "ma", "mai", "man", "mang", "mao", "me", "mei", "men", "meng", "mi", "mian", "miao", "mie", "min", "ming", "miu", "mo", "mou", "mu",
        "na", "nai", "nan", "nang", "nao", "ne", "nei", "nen", "neng", "ni", "nian", "niang", "niao", "nie", "nin", "ning", "niu", "nong", "nou", "nu", "nuan", "nuo", "nue",
        "o", "ou",
        "pa", "pai", "pan", "pang", "pao", "pei", "pen", "peng", "pi", "pian", "piao", "pie", "pin", "ping", "po", "pou", "pu",
        "qi", "qia", "qian", "qiang", "qiao", "qie", "qin", "qing", "qiong", "qiu", "qu", "quan", "que", "qun",
        "ran", "rang", "rao", "re", "ren", "reng", "ri", "rong", "rou", "ru", "rua", "ruan", "rui", "run", "ruo",
        "sa", "sai", "san", "sang", "sao", "se", "sen", "seng", "sha", "shai", "shan", "shang", "shao", "she", "shei", "shen", "sheng", "shi", "shou", "shu", "shua", "shuai", "shuan", "shuang", "shui", "shun", "shuo", "si", "song", "sou", "su", "suan", "sui", "sun", "suo",
        "ta", "tai", "tan", "tang", "tao", "te", "teng", "ti", "tian", "tiao", "tie", "ting", "tong", "tou", "tu", "tuan", "tui", "tun", "tuo",
        "wa", "wai", "wan", "wang", "wei", "wen", "weng", "wo", "wu",
        "xi", "xia", "xian", "xiang", "xiao", "xie", "xin", "xing", "xiong", "xiu", "xu", "xuan", "xue", "xun",
        "ya", "yan", "yang", "yao", "ye", "yi", "yin", "ying", "yo", "yong", "you", "yu", "yuan", "yue", "yun",
        "za", "zai", "zan", "zang", "zao", "ze", "zei", "zen", "zeng", "zha", "zhai", "zhan", "zhang", "zhao", "zhe", "zhei", "zhen", "zheng", "zhi", "zhong", "zhou", "zhu", "zhua", "zhuai", "zhuan", "zhuang", "zhui", "zhun", "zhuo", "zi", "zong", "zou", "zu", "zuan", "zui", "zun", "zuo"
    ]

    /// Split a merged pinyin run into syllables by longest-match against
    /// the syllable table, with backtracking (dynamic programming from
    /// the end, so a greedy first choice that dead-ends is undone).
    /// "mengyu" -> ["meng", "yu"], "houmengyu" -> ["hou", "meng", "yu"],
    /// "zhangsan" -> ["zhang", "san"].
    /// Returns nil when the word cannot be fully covered by valid
    /// syllables — callers then keep the word as-is, so English words
    /// like "smith" and "john" are never mangled.
    static func segmentPinyin(_ word: String) -> [String]? {
        let lower = word.lowercased()
        guard !lower.isEmpty, lower.allSatisfy({ $0.isLetter }) else { return nil }
        let chars = Array(lower)
        // dp[i] = segmentation of the suffix starting at i, or nil when
        // that suffix cannot be covered by valid syllables.
        var dp: [[String]?] = Array(repeating: nil, count: chars.count + 1)
        dp[chars.count] = []
        for i in (0..<chars.count).reversed() {
            var found: [String]? = nil
            // Longest syllable first: "zhuang" (6) before "zhua" (4).
            let maxLen = min(6, chars.count - i)
            for len in (1...maxLen).reversed() {
                let candidate = String(chars[i..<(i + len)])
                guard pinyinSyllables.contains(candidate) else { continue }
                if let rest = dp[i + len] {
                    found = [candidate] + rest
                    break
                }
            }
            dp[i] = found
        }
        return dp[0]
    }

    /// Encode a string of letters to its T9 digit sequence.
    /// Letters with no key (and all non-letters) are skipped.
    /// "zhang" -> "94264", "li" -> "54".
    static func encodeLetters(_ text: String) -> String {
        String(text.lowercased().compactMap { letterToDigit[$0] })
    }

    // MARK: - Direct initials (independent path)

    /// One initial letter per CJK character (first letter of that
    /// character's own pinyin) and one per Latin word, in order.
    /// This is the canonical initials sequence of a name:
    /// "李小龙" -> ["l", "x", "l"], "建投李小龙经理" ->
    /// ["j", "t", "l", "x", "l", "j", "l"], "侯梦雨" -> ["h", "m", "y"],
    /// "John Smith" -> ["j", "s"].
    /// It does not go through `latinisedName` or `segmentPinyin`, so a
    /// merged pinyin run or a syllable-table miss can never collapse it.
    static func initialsUnits(for name: String) -> [Character] {
        var units: [Character] = []
        var latinRun = ""
        func flushLatinRun() {
            guard !latinRun.isEmpty else { return }
            for word in splitWords(transliterate(latinRun)) {
                if let first = word.lowercased().first,
                   ("a"..."z").contains(first) {
                    units.append(first)
                }
            }
            latinRun = ""
        }
        for character in name {
            if character.unicodeScalars.first.map(isCJK) == true {
                flushLatinRun()
                let pinyin = transliterate(String(character)).lowercased()
                if let first = pinyin.first, ("a"..."z").contains(first) {
                    units.append(first)
                }
            } else {
                latinRun.append(character)
            }
        }
        flushLatinRun()
        return units
    }

    /// Canonical initials digit sequence of a name, in order:
    /// "李小龙" -> "595", "建投李小龙经理" -> "5859555",
    /// "侯梦雨" -> "469", "John Smith" -> "57".
    static func initialsDigits(for name: String) -> String {
        encodeLetters(String(initialsUnits(for: name)))
    }

    /// True when every digit of `query` appears in `sequence` in
    /// order (not necessarily next to each other).
    /// "595" is a subsequence of "5859555" (建投李小龙经理), "49"
    /// is a subsequence of "469" (侯梦雨), "55" is a subsequence of
    /// "595" (李小龙). "94265" is NOT a subsequence of "595" and
    /// "469" is NOT a subsequence of "57" (John Smith).
    static func isSubsequence(_ query: String, of sequence: String) -> Bool {
        bestSubsequenceMatch(query, in: sequence) != nil
    }

    /// Best subsequence match of `query` in `sequence`: the match with
    /// the fewest skipped characters inside its span, then the
    /// earliest start — or nil when `query` is not a subsequence.
    /// For a fixed start, the greedy earliest completion gives the
    /// smallest span; trying every start finds the global best (plain
    /// greedy from the first match is NOT enough: "595" in "5859555"
    /// greedily spans 0...4 skipping 2, but starting at index 2 it is
    /// contiguous, skipping 0).
    static func bestSubsequenceMatch(_ query: String, in sequence: String) -> (skipped: Int, start: Int)? {
        let q = Array(query), s = Array(sequence)
        guard !q.isEmpty, q.count <= s.count else { return nil }
        var best: (skipped: Int, start: Int)? = nil
        for start in s.indices where s[start] == q[0] {
            var qi = 1
            var end = start
            var si = start + 1
            while qi < q.count, si < s.count {
                if s[si] == q[qi] {
                    qi += 1
                    end = si
                }
                si += 1
            }
            guard qi == q.count else { continue }
            let candidate = (skipped: (end - start + 1) - q.count, start: start)
            if best == nil
                || candidate.skipped < best!.skipped
                || (candidate.skipped == best!.skipped && candidate.start < best!.start) {
                best = candidate
            }
        }
        return best
    }

    /// Initials digits computed straight from the RAW name, without
    /// going through `latinisedName` or `segmentPinyin` at all: one
    /// initial unit per CJK character (first letter of that character's
    /// own pinyin) and one per Latin word, then every contiguous run
    /// of those units, in both orders.
    /// "侯梦雨" -> ["4", "46", "469", "6", "69", "9", "96", "964", "64"],
    /// "李小龙" -> ["5", "59", "595", "9", "95"],
    /// "John Smith" -> ["5", "57", "7", "75"].
    ///
    /// This is a safety net for the main pipeline: if transliteration
    /// ever merges syllables, returns an unexpected reading, or the
    /// syllable table misses a word, the initials still match. It only
    /// ever adds forms the main pipeline already produces when that
    /// pipeline works, and it never turns a non-match into a match
    /// (verified: "98" for 张三, "469" for John Smith and "94265"
    /// still do not match).
    static func directInitialsDigits(for name: String) -> [String] {
        let units = initialsUnits(for: name)
        guard !units.isEmpty else { return [] }
        var forms: [String] = []
        func addRuns(_ sequence: [Character]) {
            for start in sequence.indices {
                var initials = ""
                for end in start..<sequence.endIndex {
                    initials.append(sequence[end])
                    let digits = encodeLetters(initials)
                    if !digits.isEmpty, !forms.contains(digits) {
                        forms.append(digits)
                    }
                }
            }
        }
        addRuns(units)
        addRuns(Array(units.reversed()))
        return forms
    }

    /// Digit spellings of a manually entered name, for the diagnostics
    /// page's manual input. Composes the existing pipelines — no new
    /// transliteration logic here:
    ///   - fullPinyin: the full-pinyin digits ("李小龙" -> "5494265664",
    ///     "建投李小龙经理" -> "54268685494265664546454");
    ///   - fullInitials: the whole-name initials digits ("李小龙" ->
    ///     "595", "建投李小龙经理" -> "5859555");
    ///   - partialInitials: the distinct contiguous sub-run initials
    ///     digits, shortest first, capped at 12 ("李小龙" -> ["5", "9",
    ///     "59", "95"]; "建投李小龙经理" includes "55", "555", "595").
    /// Empty for an empty name.
    static func manualEntryDigits(for name: String) -> (fullPinyin: String, fullInitials: String, partialInitials: [String]) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return ("", "", []) }
        let fullPinyin = encodeLetters(pinyinForms(for: trimmed).full)
        let fullInitials = initialsDigits(for: trimmed)
        let partial = directInitialsDigits(for: trimmed)
            .filter { $0 != fullInitials }
            .sorted { $0.count != $1.count ? $0.count < $1.count : $0 < $1 }
        return (fullPinyin, fullInitials, Array(partial.prefix(12)))
    }

    // MARK: - Precomputed index

    /// A contact plus every digit form it can be found by, computed ONCE
    /// when contacts load. Filtering a keystroke then only does cheap
    /// `String.contains` checks on these short strings — no
    /// CFStringTransform, no pinyin conversion on the main thread.
    ///
    /// Codable so the built index can be saved to disk (see
    /// T9IndexCache) and restored on the next launch without rebuilding.
    struct IndexedContact: Codable {
        let contact: AppContact
        /// Digit encodings of every name form (full, initials, per-word,
        /// per-syllable runs, both word orders). Only digits 2-9.
        let nameDigits: [String]
        /// Canonical initials digit sequence of every name variant, in
        /// order ("建投李小龙经理" -> "5859555"). Used for subsequence
        /// initials matching and for ranking.
        let initialsSequences: [String]
        /// Digits-only phone numbers, for substring matching.
        let phoneDigits: [String]

        func matches(digits: String) -> Bool {
            matchesName(digits: digits) || matchesNumber(digits: digits)
        }

        /// True when the query matches any name digit form, or is a
        /// subsequence of any variant's initials sequence.
        func matchesName(digits: String) -> Bool {
            guard !digits.isEmpty else { return false }
            if nameDigits.contains(where: { $0.contains(digits) }) { return true }
            return initialsSequences.contains { T9Engine.isSubsequence(digits, of: $0) }
        }

        /// True when the query matches a phone number only.
        func matchesNumber(digits: String) -> Bool {
            guard !digits.isEmpty else { return false }
            return phoneDigits.contains(where: { $0.contains(digits) })
        }

        /// Best initials-match quality of `digits` across all name
        /// variants' initials sequences, or nil when the initials do
        /// not match at all.
        /// Tier 0 = exact full-initials, 1 = prefix of the initials,
        /// 2 = contiguous substring, 3 = subsequence (order kept, gaps
        /// allowed). Within a tier, fewer skipped characters and an
        /// earlier start are better.
        func initialsMatchQuality(digits: String) -> (tier: Int, skipped: Int, start: Int)? {
            var best: (tier: Int, skipped: Int, start: Int)? = nil
            for sequence in initialsSequences {
                let candidate: (tier: Int, skipped: Int, start: Int)?
                if sequence == digits {
                    candidate = (0, 0, 0)
                } else if sequence.hasPrefix(digits) {
                    candidate = (1, 0, 0)
                } else if let range = sequence.range(of: digits) {
                    candidate = (2, 0, sequence.distance(from: sequence.startIndex, to: range.lowerBound))
                } else if let sub = T9Engine.bestSubsequenceMatch(digits, in: sequence) {
                    candidate = (3, sub.skipped, sub.start)
                } else {
                    candidate = nil
                }
                if let candidate {
                    if best == nil
                        || candidate.tier < best!.tier
                        || (candidate.tier == best!.tier && candidate.skipped < best!.skipped)
                        || (candidate.tier == best!.tier && candidate.skipped == best!.skipped && candidate.start < best!.start) {
                        best = candidate
                    }
                    if candidate.tier == 0 { break } // cannot do better
                }
            }
            return best
        }

        /// Best name-match tier for `digits`: initials tiers 0-3, or
        /// tier 4 when the name matches through another digit form
        /// (full pinyin, per-syllable runs). nil = no name match.
        func nameMatchTier(digits: String) -> (tier: Int, skipped: Int, start: Int)? {
            if let quality = initialsMatchQuality(digits: digits) { return quality }
            if matchesName(digits: digits) { return (4, 0, 0) }
            return nil
        }
    }

    /// Build the search index for a contact list. Call once after loading
    /// contacts, not per keystroke.
    static func index(contacts: [AppContact]) -> [IndexedContact] {
        contacts.map { contact in
            IndexedContact(
                contact: contact,
                nameDigits: digitForms(for: contact),
                initialsSequences: initialsSequences(for: contact),
                phoneDigits: contact.phoneNumbers.map { $0.filter { $0.isNumber } }
            )
        }
    }

    /// Canonical initials digit sequence of every name variant of a
    /// contact, in order. Each variant gets its own sequence, so a
    /// long stored name such as "建投李小龙经理" ("5859555") is
    /// findable by "595" (the 李小龙 part) as well as by its full
    /// initials, and a nickname or organisation name is searchable
    /// by its own initials too.
    static func initialsSequences(for contact: AppContact) -> [String] {
        nameVariants(for: contact)
            .map { initialsDigits(for: $0) }
            .filter { !$0.isEmpty }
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
    /// A word that is still a merged pinyin run (e.g. "mengyu" from a
    /// phonetic name with no space, or "houmengyu" typed as one word)
    /// is first split into syllables, so "houmengyu" still yields the
    /// "469" (hmy) initials form. Words that cannot be fully segmented
    /// (English words such as "smith") are kept as-is.
    static func digitForms(for name: String) -> [String] {
        let words = latinisedName(name)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .flatMap { word -> [String] in
                if let segmented = segmentPinyin(word), segmented.count > 1 {
                    return segmented
                }
                return [word]
            }
        guard !words.isEmpty else { return [] }
        var forms = digitForms(forWords: words) + digitForms(forWords: Array(words.reversed()))
        // Direct initials, independent of the pipeline above: even if
        // latinisedName or segmentPinyin ever mis-splits a name, the
        // raw-character initials (469 for 侯梦雨, 595 for 李小龙) are
        // still indexed.
        for form in directInitialsDigits(for: name) where !forms.contains(form) {
            forms.append(form)
        }
        // De-duplicate (the same form can come from either word order).
        var seen: Set<String> = []
        forms.removeAll { !seen.insert($0).inserted }
        return forms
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
        // Full digits.
        add(wordDigits.joined())
        // Initials digits of every contiguous run, not just the whole
        // name: "69" (my, 梦雨) and "95" (xl, 小龙) must find 侯梦雨 and
        // 李小龙, and "46" (hm, 侯梦) is a valid run too. The whole-name
        // initials ("469" for hmy) are the start == 0, end == last run.
        for start in words.indices {
            var initials = ""
            for end in start..<words.endIndex {
                if let first = words[end].first { initials.append(first) }
                add(encodeLetters(initials))
            }
        }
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
    /// Plus the initials subsequence rule: the query's digits appear
    /// in order in the name's canonical initials sequence, gaps
    /// allowed — "595" finds "建投李小龙经理" ("5859555"), "49"
    /// finds 侯梦雨 ("469"), "55" finds 李小龙 ("595").
    static func nameMatches(name: String, digits: String) -> Bool {
        guard !digits.isEmpty, digits.allSatisfy({ $0.isNumber }) else { return false }
        if digitForms(for: name).contains { $0.contains(digits) } { return true }
        return isSubsequence(digits, of: initialsDigits(for: name))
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
        if digitForms(for: contact).contains { $0.contains(digits) } {
            return true
        }
        return initialsSequences(for: contact).contains { isSubsequence(digits, of: $0) }
    }

    /// Contacts whose name or number matches the typed digits: name
    /// matches first (ranked by match quality), then number-only matches.
    /// Builds the index on the fly; prefer `filter(index:digits:)` with
    /// a precomputed index in hot paths such as the dial pad.
    static func filter(contacts: [AppContact], digits: String) -> [AppContact] {
        guard !digits.isEmpty else { return [] }
        return filter(index: index(contacts: contacts), digits: digits)
    }

    /// Fast path: filter a precomputed index. Only cheap substring
    /// checks run here, so this is safe to call on every keystroke.
    /// Name matches come first, ranked by match quality — exact
    /// full-initials, then initials prefix, then initials contiguous
    /// substring, then initials subsequence (fewer skipped characters
    /// and an earlier start first), then other name forms (full
    /// pinyin, per-syllable runs) — and only then contacts that match
    /// only by phone number: a short query like 469 is a substring
    /// of many phone numbers, and without this ordering those
    /// number-only matches could fill the dial pad's 20-result list and
    /// bury the contact whose name actually matches. Within the same
    /// quality, the original contact order is kept.
    static func filter(index: [IndexedContact], digits: String) -> [AppContact] {
        guard !digits.isEmpty else { return [] }
        var scored: [(contact: AppContact, tier: Int, skipped: Int, start: Int, order: Int)] = []
        var numberOnly: [AppContact] = []
        for (order, entry) in index.enumerated() {
            if let tier = entry.nameMatchTier(digits: digits) {
                scored.append((entry.contact, tier.tier, tier.skipped, tier.start, order))
            } else if entry.matchesNumber(digits: digits) {
                numberOnly.append(entry.contact)
            }
        }
        scored.sort {
            if $0.tier != $1.tier { return $0.tier < $1.tier }
            if $0.skipped != $1.skipped { return $0.skipped < $1.skipped }
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.order < $1.order
        }
        return scored.map { $0.contact } + numberOnly
    }
}
