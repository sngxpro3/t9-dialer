import XCTest
@testable import T9Dialer

final class T9EngineTests: XCTestCase {

    func testDigitMapping() {
        XCTAssertEqual(T9Engine.encodeLetters("abc"), "222")
        XCTAssertEqual(T9Engine.encodeLetters("zhang"), "94264")
        XCTAssertEqual(T9Engine.encodeLetters("li"), "54")
    }

    func testPinyinFormsForChineseName() {
        let forms = T9Engine.pinyinForms(for: "张三")
        XCTAssertEqual(forms.full, "zhangsan")
        XCTAssertEqual(forms.initials, "zs")
    }

    func testNameMatchesFullPinyin() {
        // 94264 = Z H A N G
        XCTAssertTrue(T9Engine.nameMatches(name: "张三", digits: "94264"))
        XCTAssertTrue(T9Engine.nameMatches(name: "张三", digits: "9426"))
        XCTAssertFalse(T9Engine.nameMatches(name: "张三", digits: "94265"))
    }

    func testNameMatchesInitials() {
        // 9 = Z, 7 = S  -> "zs" -> "97"
        XCTAssertTrue(T9Engine.nameMatches(name: "张三", digits: "97"))
        XCTAssertFalse(T9Engine.nameMatches(name: "张三", digits: "98"))
    }

    func testNameMatchesEnglishName() {
        XCTAssertTrue(T9Engine.nameMatches(name: "John Smith", digits: "5646")) // JOHN
        XCTAssertTrue(T9Engine.nameMatches(name: "John Smith", digits: "57"))   // JS
    }

    func testNumberMatches() {
        XCTAssertTrue(T9Engine.numberMatches(number: "138 0013 8000", digits: "8000"))
        XCTAssertTrue(T9Engine.numberMatches(number: "+86 13800138000", digits: "138"))
        XCTAssertFalse(T9Engine.numberMatches(number: "13800138000", digits: "999"))
    }

    func testFilter() {
        let contacts = [
            AppContact(id: "1", givenName: "三", familyName: "张", phoneNumbers: ["13800138000"]),
            AppContact(id: "2", givenName: "John", familyName: "Smith", phoneNumbers: ["5551234"]),
        ]
        XCTAssertEqual(T9Engine.filter(contacts: contacts, digits: "9426").map { $0.id }, ["1"])
        XCTAssertEqual(T9Engine.filter(contacts: contacts, digits: "5646").map { $0.id }, ["2"])
        XCTAssertEqual(T9Engine.filter(contacts: contacts, digits: "138").map { $0.id }, ["1"])
        XCTAssertTrue(T9Engine.filter(contacts: contacts, digits: "").isEmpty)
    }

    // MARK: - Substring / per-syllable matching (regression tests)

    func testSecondSyllableMatches() {
        // 726 = S A N, the second syllable of 张三 — previously prefix-only
        // matching missed it entirely.
        XCTAssertTrue(T9Engine.nameMatches(name: "张三", digits: "726"))
        XCTAssertTrue(T9Engine.matches(
            contact: AppContact(id: "1", givenName: "三", familyName: "张", phoneNumbers: ["13800138000"]),
            digits: "726"))
    }

    func testSubstringOfFullPinyinMatches() {
        // 426 is a substring of "94264726" (zhangsan), not a prefix.
        XCTAssertTrue(T9Engine.nameMatches(name: "张三", digits: "426"))
        // 9426 is xiao on its own; 5664 is long on its own.
        XCTAssertTrue(T9Engine.nameMatches(name: "李小龙", digits: "9426")) // xiao
        XCTAssertTrue(T9Engine.nameMatches(name: "李小龙", digits: "5664")) // long
    }

    func testFamilyNameAloneMatchesEnglishName() {
        // 76484 = S M I T H — the family name on its own.
        XCTAssertTrue(T9Engine.nameMatches(name: "John Smith", digits: "76484"))
        XCTAssertTrue(T9Engine.matches(
            contact: AppContact(id: "2", givenName: "John", familyName: "Smith", phoneNumbers: ["5551234"]),
            digits: "76484"))
    }

    func testInitialsBothOrdersMatch() {
        // 57 = js, 75 = sj — both word orders are indexed.
        XCTAssertTrue(T9Engine.nameMatches(name: "John Smith", digits: "57"))
        XCTAssertTrue(T9Engine.nameMatches(name: "John Smith", digits: "75"))
        let contact = AppContact(id: "2", givenName: "John", familyName: "Smith", phoneNumbers: ["5551234"])
        XCTAssertTrue(T9Engine.matches(contact: contact, digits: "57"))
        XCTAssertTrue(T9Engine.matches(contact: contact, digits: "75"))
    }

    func testNicknameMatches() {
        let contact = AppContact(
            id: "3", givenName: "明", familyName: "王", phoneNumbers: ["13900001111"],
            nickname: "阿强")
        // "阿强" -> a qiang -> full digits "274264", which contains "274".
        XCTAssertTrue(T9Engine.matches(contact: contact, digits: "274"))
        XCTAssertEqual(T9Engine.filter(contacts: [contact], digits: "274").map { $0.id }, ["3"])
    }

    func testPrecomputedIndexMatches() {
        let contacts = [
            AppContact(id: "1", givenName: "三", familyName: "张", phoneNumbers: ["13800138000"]),
            AppContact(id: "2", givenName: "John", familyName: "Smith", phoneNumbers: ["5551234"]),
        ]
        let index = T9Engine.index(contacts: contacts)
        XCTAssertEqual(T9Engine.filter(index: index, digits: "726").map { $0.id }, ["1"])
        XCTAssertEqual(T9Engine.filter(index: index, digits: "76484").map { $0.id }, ["2"])
        XCTAssertEqual(T9Engine.filter(index: index, digits: "75").map { $0.id }, ["2"])
        XCTAssertEqual(T9Engine.filter(index: index, digits: "426").map { $0.id }, ["1"])
        XCTAssertTrue(T9Engine.filter(index: index, digits: "").isEmpty)
    }

    // MARK: - Multi-syllable given names (侯梦雨 regression)

    func testThreeCharacterNameInitials() {
        // 侯梦雨 -> hou meng yu -> initials hmy -> 469. Previously the
        // whole name was transliterated as one token "mengyu", which
        // collapsed the initials to "hm" (46), so 469 never matched.
        XCTAssertTrue(T9Engine.nameMatches(name: "侯梦雨", digits: "469"))
        XCTAssertTrue(T9Engine.matches(
            contact: AppContact(id: "4", givenName: "梦雨", familyName: "侯", phoneNumbers: ["13800000000"]),
            digits: "469"))
        // Sub-runs of the same name.
        XCTAssertTrue(T9Engine.nameMatches(name: "侯梦雨", digits: "69"))   // 梦雨 initials my
        XCTAssertTrue(T9Engine.nameMatches(name: "侯梦雨", digits: "98"))   // 雨 yu
        XCTAssertTrue(T9Engine.nameMatches(name: "侯梦雨", digits: "468"))  // 侯 hou
        XCTAssertTrue(T9Engine.nameMatches(name: "侯梦雨", digits: "6364")) // 梦 meng
        // Full pinyin still works.
        XCTAssertTrue(T9Engine.nameMatches(name: "侯梦雨", digits: "468636498"))
    }

    func testThreeCharacterNameInitialsLiXiaoLong() {
        // 李小龙 -> li xiao long -> initials lxl -> 595 (was "lx" -> 59).
        XCTAssertTrue(T9Engine.nameMatches(name: "李小龙", digits: "595"))
        XCTAssertTrue(T9Engine.nameMatches(name: "李小龙", digits: "95")) // 小龙 initials xl
        XCTAssertTrue(T9Engine.matches(
            contact: AppContact(id: "5", givenName: "小龙", familyName: "李", phoneNumbers: ["13800000001"]),
            digits: "595"))
    }

    func testLatinisedNameSplitsSyllables() {
        XCTAssertEqual(T9Engine.latinisedName("侯梦雨"), "hou meng yu")
        XCTAssertEqual(T9Engine.latinisedName("李小龙"), "li xiao long")
        XCTAssertEqual(T9Engine.latinisedName("John Smith"), "john smith")
        let forms = T9Engine.pinyinForms(for: "侯梦雨")
        XCTAssertEqual(forms.full, "houmengyu")
        XCTAssertEqual(forms.initials, "hmy")
    }

    func testMergedPinyinInputStillSegments() {
        // The key regression, through the real code path (not a
        // hand-built syllable list): even if the pinyin arrives merged
        // with no spaces, the syllable-segmentation fallback must still
        // produce the 469 initials form.
        XCTAssertTrue(T9Engine.nameMatches(name: "houmengyu", digits: "469"))
        XCTAssertTrue(T9Engine.nameMatches(name: "hou mengyu", digits: "469"))
        XCTAssertTrue(T9Engine.nameMatches(name: "xiaolong", digits: "9426")) // xiao
        XCTAssertTrue(T9Engine.nameMatches(name: "lixiaolong", digits: "595")) // lxl
        // And a word that is not pinyin at all is left alone.
        XCTAssertTrue(T9Engine.nameMatches(name: "John Smith", digits: "5646"))
        XCTAssertFalse(T9Engine.nameMatches(name: "John Smith", digits: "469"))
    }

    func testNameMatchesRankBeforeNumberOnlyMatches() {
        let named = AppContact(id: "hou", givenName: "梦雨", familyName: "侯", phoneNumbers: ["13800000000"])
        // Phone number merely contains 469; the name does not match 469.
        let numberOnly = AppContact(id: "num", givenName: "伟", familyName: "王", phoneNumbers: ["13900469000"])
        let index = T9Engine.index(contacts: [numberOnly, named])
        // Name match first even though the number-only contact came first.
        XCTAssertEqual(T9Engine.filter(index: index, digits: "469").map { $0.id }, ["hou", "num"])
    }

    // MARK: - Direct initials path (v1.1.3 hardening)

    func testDirectInitialsPath() {
        // Computed straight from the raw characters, independent of
        // latinisedName / segmentPinyin. Runs in both orders, like the
        // main pipeline (hence 79 for 张三, 75 for John Smith).
        XCTAssertEqual(T9Engine.directInitialsDigits(for: "侯梦雨"),
                       ["4", "46", "469", "6", "69", "9", "96", "964", "64"])
        XCTAssertEqual(T9Engine.directInitialsDigits(for: "李小龙"),
                       ["5", "59", "595", "9", "95"])
        XCTAssertEqual(T9Engine.directInitialsDigits(for: "张三"),
                       ["9", "97", "7", "79"])
        XCTAssertEqual(T9Engine.directInitialsDigits(for: "John Smith"),
                       ["5", "57", "7", "75"])
        XCTAssertEqual(T9Engine.directInitialsDigits(for: "王小明"),
                       ["9", "99", "996", "96", "6", "69", "699"])
    }

    func testDirectInitialsFindsHouMengYuAndLiXiaoLong() {
        XCTAssertTrue(T9Engine.nameMatches(name: "侯梦雨", digits: "469"))
        XCTAssertTrue(T9Engine.matches(
            contact: AppContact(id: "4", givenName: "梦雨", familyName: "侯", phoneNumbers: ["13800000000"]),
            digits: "469"))
        XCTAssertTrue(T9Engine.nameMatches(name: "李小龙", digits: "595"))
        // Merged pinyin input still works through the same path.
        XCTAssertTrue(T9Engine.nameMatches(name: "houmengyu", digits: "469"))
    }

    func testDirectInitialsAddsNoFalseMatches() {
        XCTAssertFalse(T9Engine.nameMatches(name: "张三", digits: "98"))
        XCTAssertFalse(T9Engine.nameMatches(name: "John Smith", digits: "469"))
        XCTAssertFalse(T9Engine.nameMatches(name: "张三", digits: "94265"))
    }

    func testAppVersionFormatting() {
        XCTAssertEqual(AppVersion.format(shortVersion: "1.1.6", build: "6"), "v1.1.6 (6)")
        XCTAssertEqual(AppVersion.format(shortVersion: "1.1.5", build: "5"), "v1.1.5 (5)")
        XCTAssertEqual(AppVersion.format(shortVersion: "1.1.4", build: "4"), "v1.1.4 (4)")
        XCTAssertEqual(AppVersion.format(shortVersion: "1.0", build: "1"), "v1.0 (1)")
        // The runtime version string is never empty and always starts
        // with "v" (in the app it reads the bundle: "v1.1.6 (6)").
        XCTAssertTrue(AppVersion.displayString().hasPrefix("v"))
    }

    // MARK: - Initials subsequence matching (v1.1.4 redesign)

    func testInitialsDigitsSequence() {
        // One digit per character, in order: 建投李小龙经理 ->
        // j t l x l j l -> 5859555.
        XCTAssertEqual(T9Engine.initialsDigits(for: "李小龙"), "595")
        XCTAssertEqual(T9Engine.initialsDigits(for: "建投李小龙经理"), "5859555")
        XCTAssertEqual(T9Engine.initialsDigits(for: "侯梦雨"), "469")
        XCTAssertEqual(T9Engine.initialsDigits(for: "John Smith"), "57")
        XCTAssertEqual(T9Engine.initialsDigits(for: "张三"), "97")
    }

    func testIsSubsequence() {
        XCTAssertTrue(T9Engine.isSubsequence("595", of: "5859555"))
        XCTAssertTrue(T9Engine.isSubsequence("555", of: "5859555"))
        XCTAssertTrue(T9Engine.isSubsequence("55", of: "5859555"))
        XCTAssertTrue(T9Engine.isSubsequence("49", of: "469"))
        XCTAssertTrue(T9Engine.isSubsequence("55", of: "595"))
        XCTAssertFalse(T9Engine.isSubsequence("94265", of: "595"))
        XCTAssertFalse(T9Engine.isSubsequence("469", of: "57"))
        XCTAssertFalse(T9Engine.isSubsequence("5955", of: "595"))
    }

    func testBestSubsequenceMatchPrefersFewestSkipped() {
        // "595" in "5859555": a plain greedy match from index 0 spans
        // 0...4 and skips 2 characters, but starting at index 2 it is
        // contiguous (skipped 0) — the best match must find that.
        let best = T9Engine.bestSubsequenceMatch("595", in: "5859555")
        XCTAssertEqual(best?.skipped, 0)
        XCTAssertEqual(best?.start, 2)
        // A true subsequence-only match: "895" skips the 5 at index 2.
        let gapped = T9Engine.bestSubsequenceMatch("895", in: "5859555")
        XCTAssertEqual(gapped?.skipped, 1)
        XCTAssertEqual(gapped?.start, 1)
        XCTAssertNil(T9Engine.bestSubsequenceMatch("94265", in: "595"))
    }

    func testSubsequenceFindsLongName() {
        // 建投李小龙经理 -> jtlxljl -> "5859555". 595 is the 李小龙
        // part, 555 / 55 are the trailing runs, 895 is a true
        // subsequence (gaps allowed).
        XCTAssertTrue(T9Engine.nameMatches(name: "建投李小龙经理", digits: "595"))
        XCTAssertTrue(T9Engine.nameMatches(name: "建投李小龙经理", digits: "555"))
        XCTAssertTrue(T9Engine.nameMatches(name: "建投李小龙经理", digits: "55"))
        XCTAssertTrue(T9Engine.nameMatches(name: "建投李小龙经理", digits: "5859555"))
        XCTAssertTrue(T9Engine.nameMatches(name: "建投李小龙经理", digits: "895"))
        // Through the contact path and the precomputed index as well.
        let contact = AppContact(id: "6", givenName: "建投李小龙经理", familyName: "", phoneNumbers: ["13800000002"])
        XCTAssertTrue(T9Engine.matches(contact: contact, digits: "595"))
        XCTAssertTrue(T9Engine.matches(contact: contact, digits: "555"))
        XCTAssertTrue(T9Engine.matches(contact: contact, digits: "895"))
        let index = T9Engine.index(contacts: [contact])
        XCTAssertEqual(T9Engine.filter(index: index, digits: "595").map { $0.id }, ["6"])
        XCTAssertEqual(T9Engine.filter(index: index, digits: "895").map { $0.id }, ["6"])
    }

    func testSubsequenceInitialsForHouMengYuAndLiXiaoLong() {
        // 49 is not a contiguous run of hmy — it skips m — and 55 is
        // not a contiguous run of lxl; both only match through the
        // subsequence rule (55 proves it: no digit form of 李小龙
        // contains "55" at all).
        XCTAssertTrue(T9Engine.nameMatches(name: "侯梦雨", digits: "49"))
        XCTAssertTrue(T9Engine.nameMatches(name: "侯梦雨", digits: "46"))
        XCTAssertTrue(T9Engine.nameMatches(name: "侯梦雨", digits: "69"))
        XCTAssertTrue(T9Engine.nameMatches(name: "李小龙", digits: "55"))
        XCTAssertTrue(T9Engine.nameMatches(name: "李小龙", digits: "595"))
    }

    func testExactInitialsRankBeforeSubsequence() {
        let exact = AppContact(id: "lxl", givenName: "小龙", familyName: "李", phoneNumbers: ["13800000001"])
        let long = AppContact(id: "mgr", givenName: "建投李小龙经理", familyName: "", phoneNumbers: ["13800000002"])
        // Query 595: 李小龙 is an exact full-initials match, the long
        // name only contains it — exact must come first even when the
        // long name is listed first.
        let index = T9Engine.index(contacts: [long, exact])
        XCTAssertEqual(T9Engine.filter(index: index, digits: "595").map { $0.id }, ["lxl", "mgr"])
        // Query 895: 谭文军 is an exact initials match (t w j), the
        // long name only matches as a subsequence — exact first.
        let tan = AppContact(id: "twj", givenName: "文军", familyName: "谭", phoneNumbers: ["13800000003"])
        let index2 = T9Engine.index(contacts: [long, tan])
        XCTAssertEqual(T9Engine.filter(index: index2, digits: "895").map { $0.id }, ["twj", "mgr"])
    }

    func testSubsequenceAddsNoFalseMatches() {
        // The new rule only ever matches digits that appear in order
        // in the initials — it cannot invent a match: "94265" has no
        // path through 李小龙's initials "595", and "469" has no path
        // through John Smith's initials "57".
        XCTAssertFalse(T9Engine.isSubsequence("94265", of: T9Engine.initialsDigits(for: "李小龙")))
        XCTAssertFalse(T9Engine.isSubsequence("469", of: T9Engine.initialsDigits(for: "John Smith")))
        XCTAssertFalse(T9Engine.nameMatches(name: "John Smith", digits: "469"))
        // NOTE: "94265" DOES still match 李小龙 through full pinyin
        // ("xiaol", the first five letters of "xiaolong") — that is
        // the untouched full-pinyin substring rule, not an initials
        // false positive, and it must keep working.
        XCTAssertTrue(T9Engine.nameMatches(name: "李小龙", digits: "94265"))
    }

    // MARK: - Manual name entry (v1.1.5 diagnostics)

    func testManualEntryDigitsLiXiaoLong() {
        let spellings = T9Engine.manualEntryDigits(for: "李小龙")
        XCTAssertEqual(spellings.fullPinyin, "5494265664") // lixiaolong
        XCTAssertEqual(spellings.fullInitials, "595")      // lxl
        // Partial initials: sub-runs only (full initials excluded),
        // shortest first.
        XCTAssertEqual(spellings.partialInitials, ["5", "9", "59", "95"])
        XCTAssertTrue(spellings.partialInitials.contains("95")) // 小龙 xl
        XCTAssertFalse(spellings.partialInitials.contains("595"))
    }

    func testManualEntryDigitsLongName() {
        let spellings = T9Engine.manualEntryDigits(for: "建投李小龙经理")
        XCTAssertEqual(spellings.fullPinyin, "54268685494265664546454") // jiantoulixiaolongjingli
        XCTAssertEqual(spellings.fullInitials, "5859555") // jtlxljl
        XCTAssertTrue(spellings.partialInitials.contains("555"))
        XCTAssertTrue(spellings.partialInitials.contains("595")) // 李小龙 part
        XCTAssertFalse(spellings.partialInitials.contains("5859555"))
        XCTAssertLessThanOrEqual(spellings.partialInitials.count, 12)
    }

    func testManualEntryDigitsEmptyName() {
        let spellings = T9Engine.manualEntryDigits(for: "")
        XCTAssertEqual(spellings.fullPinyin, "")
        XCTAssertEqual(spellings.fullInitials, "")
        XCTAssertTrue(spellings.partialInitials.isEmpty)
        XCTAssertEqual(T9Engine.manualEntryDigits(for: "   ").fullInitials, "")
    }

    // MARK: - Index cache & background sync (v1.1.6)

    private func sampleCacheContacts() -> [AppContact] {
        [
            AppContact(id: "lxl", givenName: "小龙", familyName: "李", phoneNumbers: ["13800000001"]),
            AppContact(id: "zs", givenName: "三", familyName: "张", phoneNumbers: ["13800000002"]),
            AppContact(id: "js", givenName: "John", familyName: "Smith", phoneNumbers: ["13800000003"]),
        ]
    }

    func testIndexCacheRoundTrip() {
        // Encode a built index to JSON and decode it back: every digit
        // form, initials sequence and phone digit must survive exactly,
        // or a restored index would match differently from a fresh one.
        let contacts = sampleCacheContacts() + [
            AppContact(id: "hmy", givenName: "梦雨", familyName: "侯", phoneNumbers: ["13800000004"]),
        ]
        let index = T9Engine.index(contacts: contacts)
        let file = T9IndexCache.CacheFile(version: T9IndexCache.fileVersion, entries: index)
        let data = try! JSONEncoder().encode(file)
        let decoded = try! JSONDecoder().decode(T9IndexCache.CacheFile.self, from: data)
        XCTAssertEqual(decoded.version, T9IndexCache.fileVersion)
        XCTAssertEqual(decoded.entries.count, index.count)
        for (original, restored) in zip(index, decoded.entries) {
            XCTAssertEqual(restored.contact, original.contact)
            XCTAssertEqual(restored.nameDigits, original.nameDigits)
            XCTAssertEqual(restored.initialsSequences, original.initialsSequences)
            XCTAssertEqual(restored.phoneDigits, original.phoneDigits)
        }
    }

    func testIndexCacheFileRoundTripOnDisk() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("t9-index-cache-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        // Nothing there yet.
        XCTAssertNil(T9IndexCache.load(from: url))
        let index = T9Engine.index(contacts: sampleCacheContacts())
        T9IndexCache.save(index, to: url)
        let loaded = T9IndexCache.load(from: url)
        XCTAssertEqual(loaded?.count, index.count)
        XCTAssertEqual(loaded?.map { $0.contact.id }, index.map { $0.contact.id })
        XCTAssertEqual(loaded?.first?.nameDigits, index.first?.nameDigits)
        // A file with a future version is treated as missing.
        let future = T9IndexCache.CacheFile(version: 99, entries: index)
        try! JSONEncoder().encode(future).write(to: url, options: [.atomic])
        XCTAssertNil(T9IndexCache.load(from: url))
        // Corrupt data is treated as missing, not a crash.
        try! "not json".data(using: .utf8)!.write(to: url, options: [.atomic])
        XCTAssertNil(T9IndexCache.load(from: url))
    }

    func testIndexDiffReportsAddedRemovedChanged() {
        let cached = T9Engine.index(contacts: [
            AppContact(id: "lxl", givenName: "小龙", familyName: "李", phoneNumbers: ["13800000001"]),
            AppContact(id: "zs", givenName: "三", familyName: "张", phoneNumbers: ["13800000002"]),
            AppContact(id: "js", givenName: "John", familyName: "Smith", phoneNumbers: ["13800000003"]),
        ])
        let fresh = [
            AppContact(id: "lxl", givenName: "小龙", familyName: "李", phoneNumbers: ["13800000001"]), // unchanged
            AppContact(id: "zs", givenName: "三", familyName: "张", phoneNumbers: ["13900000002"]), // number changed
            AppContact(id: "mgr", givenName: "建投李小龙经理", familyName: "", phoneNumbers: ["13800000004"]), // added
        ]
        let diff = T9IndexCache.diff(cached: cached, fresh: fresh)
        XCTAssertEqual(diff.added.map { $0.id }, ["mgr"])
        XCTAssertEqual(diff.removedIDs, ["js"])
        XCTAssertEqual(diff.changed.map { $0.id }, ["zs"])
        XCTAssertEqual(diff.unchangedIDs, ["lxl"])
        XCTAssertTrue(diff.hasChanges)
    }

    func testIndexDiffNoChangeIsNoOp() {
        let contacts = sampleCacheContacts()
        let cached = T9Engine.index(contacts: contacts)
        let diff = T9IndexCache.diff(cached: cached, fresh: contacts)
        XCTAssertTrue(diff.added.isEmpty)
        XCTAssertTrue(diff.removedIDs.isEmpty)
        XCTAssertTrue(diff.changed.isEmpty)
        XCTAssertEqual(diff.unchangedIDs, Set(contacts.map { $0.id }))
        XCTAssertFalse(diff.hasChanges)
    }

    func testIndexDiffFirstBuild() {
        let contacts = sampleCacheContacts()
        let diff = T9IndexCache.diff(cached: [], fresh: contacts)
        XCTAssertEqual(diff.added.map { $0.id }, contacts.map { $0.id })
        XCTAssertTrue(diff.removedIDs.isEmpty)
        XCTAssertTrue(diff.changed.isEmpty)
        XCTAssertTrue(diff.hasChanges)
    }

    func testIndexDiffDetectsNicknameChange() {
        let cached = T9Engine.index(contacts: [
            AppContact(id: "lxl", givenName: "小龙", familyName: "李", phoneNumbers: ["13800000001"]),
        ])
        // Same name and number, only a nickname was added: the index
        // entry must still be rebuilt (nickname is a searchable variant).
        let fresh = [
            AppContact(id: "lxl", givenName: "小龙", familyName: "李", phoneNumbers: ["13800000001"], nickname: "小李"),
        ]
        let diff = T9IndexCache.diff(cached: cached, fresh: fresh)
        XCTAssertEqual(diff.changed.map { $0.id }, ["lxl"])
        XCTAssertTrue(diff.added.isEmpty)
        XCTAssertTrue(diff.unchangedIDs.isEmpty)
    }

    func testMergedIndexKeepsFreshOrderAndDropsRemoved() {
        let old = [
            AppContact(id: "lxl", givenName: "小龙", familyName: "李", phoneNumbers: ["13800000001"]),
            AppContact(id: "zs", givenName: "三", familyName: "张", phoneNumbers: ["13800000002"]),
            AppContact(id: "js", givenName: "John", familyName: "Smith", phoneNumbers: ["13800000003"]),
        ]
        let cached = T9Engine.index(contacts: old)
        let fresh = [
            AppContact(id: "mgr", givenName: "建投李小龙经理", familyName: "", phoneNumbers: ["13800000004"]),
            AppContact(id: "zs", givenName: "三", familyName: "张", phoneNumbers: ["13900000002"]),
            AppContact(id: "lxl", givenName: "小龙", familyName: "李", phoneNumbers: ["13800000001"]),
        ]
        let plan = T9IndexCache.diff(cached: cached, fresh: fresh)
        let rebuilt = T9Engine.index(contacts: plan.added + plan.changed)
        let merged = T9IndexCache.mergedIndex(cached: cached, fresh: fresh, rebuilt: rebuilt)
        // Fresh order, removed contact gone, changed entry rebuilt.
        XCTAssertEqual(merged.map { $0.contact.id }, ["mgr", "zs", "lxl"])
        XCTAssertEqual(merged[1].phoneDigits, ["13900000002"])
        // The unchanged entry is reused verbatim from the cache.
        XCTAssertEqual(merged[2].nameDigits, cached[0].nameDigits)
    }

    func testMatchingWorksFromRestoredIndex() {
        // A restored (decoded) index must match exactly like a fresh
        // one: 469 finds 侯梦雨, 595 ranks 李小龙 before the long name,
        // 555 finds the long name, 726 finds 张三, 76484 finds John Smith.
        let contacts = [
            AppContact(id: "hmy", givenName: "梦雨", familyName: "侯", phoneNumbers: ["13800000004"]),
            AppContact(id: "lxl", givenName: "小龙", familyName: "李", phoneNumbers: ["13800000001"]),
            AppContact(id: "mgr", givenName: "建投李小龙经理", familyName: "", phoneNumbers: ["13800000005"]),
            AppContact(id: "zs", givenName: "三", familyName: "张", phoneNumbers: ["13800000002"]),
            AppContact(id: "js", givenName: "John", familyName: "Smith", phoneNumbers: ["13800000003"]),
        ]
        let built = T9Engine.index(contacts: contacts)
        let data = try! JSONEncoder().encode(T9IndexCache.CacheFile(version: T9IndexCache.fileVersion, entries: built))
        let restored = try! JSONDecoder().decode(T9IndexCache.CacheFile.self, from: data).entries
        XCTAssertEqual(T9Engine.filter(index: restored, digits: "469").map { $0.id }, ["hmy"])
        XCTAssertEqual(T9Engine.filter(index: restored, digits: "595").map { $0.id }, ["lxl", "mgr"])
        XCTAssertEqual(T9Engine.filter(index: restored, digits: "555").map { $0.id }, ["mgr"])
        XCTAssertEqual(T9Engine.filter(index: restored, digits: "726").map { $0.id }, ["zs"])
        XCTAssertEqual(T9Engine.filter(index: restored, digits: "76484").map { $0.id }, ["js"])
    }

    func testSyncDeltaHasChanges() {
        let first = T9IndexCache.SyncDelta(isFirstBuild: true, addedContactCount: 3, addedContactNames: ["李小龙"], addedEntryCount: 3, removedCount: 0, changedCount: 0, totalEntryCount: 3)
        XCTAssertTrue(first.hasChanges)
        let none = T9IndexCache.SyncDelta(isFirstBuild: false, addedContactCount: 0, addedContactNames: [], addedEntryCount: 0, removedCount: 0, changedCount: 0, totalEntryCount: 3)
        XCTAssertFalse(none.hasChanges)
        let added = T9IndexCache.SyncDelta(isFirstBuild: false, addedContactCount: 1, addedContactNames: ["张三"], addedEntryCount: 1, removedCount: 0, changedCount: 0, totalEntryCount: 4)
        XCTAssertTrue(added.hasChanges)
        let removed = T9IndexCache.SyncDelta(isFirstBuild: false, addedContactCount: 0, addedContactNames: [], addedEntryCount: 0, removedCount: 1, changedCount: 0, totalEntryCount: 2)
        XCTAssertTrue(removed.hasChanges)
    }
}
