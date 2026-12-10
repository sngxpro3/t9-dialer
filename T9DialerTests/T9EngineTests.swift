import UIKit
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

    // MARK: - v1.1.7: call types, Beijing time, number normalisation, avatars

    func testCallTypeColoursAndLabels() {
        // Colours exactly as specified: native outgoing green,
        // this-app outgoing sky blue, incoming default, missed red.
        XCTAssertEqual(CallType.thisAppOutgoing.tint, .skyBlue)
        XCTAssertEqual(CallType.nativeOutgoing.tint, .green)
        XCTAssertEqual(CallType.incoming.tint, .primary)
        XCTAssertEqual(CallType.missed.tint, .red)
        XCTAssertEqual(CallType.thisAppOutgoing.label, "本机拨出")
        XCTAssertEqual(CallType.nativeOutgoing.label, "原生拨出")
        XCTAssertEqual(CallType.incoming.label, "来电")
        XCTAssertEqual(CallType.missed.label, "未接")
        XCTAssertEqual(CallType.thisAppOutgoing.iconName, "phone.arrow.up.right")
        XCTAssertEqual(CallType.nativeOutgoing.iconName, "phone.arrow.up.right")
        XCTAssertEqual(CallType.incoming.iconName, "phone.arrow.down.left")
        XCTAssertEqual(CallType.missed.iconName, "phone.down.fill")
        // The app can only create this-app outgoing records, but the
        // other types must decode and render too.
        XCTAssertEqual(CallType(rawValue: "missed"), .missed)
    }

    func testBeijingTimeFormat() {
        // 2026-12-07 12:30 UTC = 2026-12-07 20:30 in Beijing.
        XCTAssertEqual(
            CallTimeFormatter.string(from: Date(timeIntervalSince1970: 1_796_646_600)),
            "2026年12月7日 20:30"
        )
        // Day rollover: 2026-01-05 16:05 UTC = 2026-01-06 00:05 Beijing.
        // Month/day are not zero-padded ("1月6日", not "01月06日").
        XCTAssertEqual(
            CallTimeFormatter.string(from: Date(timeIntervalSince1970: 1_767_629_100)),
            "2026年1月6日 00:05"
        )
    }

    func testPhoneNumberNormalisation() {
        XCTAssertEqual(PhoneNumberNormalizer.normalizedDigits("+86 138-0013-8000"), "13800138000")
        XCTAssertEqual(PhoneNumberNormalizer.normalizedDigits("008613800138000"), "13800138000")
        XCTAssertEqual(PhoneNumberNormalizer.normalizedDigits("(138) 0013 8000"), "13800138000")
        XCTAssertEqual(PhoneNumberNormalizer.normalizedDigits("13800138000"), "13800138000")
        XCTAssertTrue(PhoneNumberNormalizer.matches("+86 138-0013-8000", "13800138000"))
        XCTAssertTrue(PhoneNumberNormalizer.matches("008613800138000", "13800138000"))
        XCTAssertTrue(PhoneNumberNormalizer.matches("8000", "13800138000")) // short dialled number
        XCTAssertFalse(PhoneNumberNormalizer.matches("13800138001", "13800138000"))
        XCTAssertFalse(PhoneNumberNormalizer.matches("999", "13800138000"))
        XCTAssertFalse(PhoneNumberNormalizer.matches("", "13800138000"))
    }

    func testContactLookupByNumber() {
        let contacts = [
            AppContact(id: "1", givenName: "三", familyName: "张", phoneNumbers: ["+86 138-0013-8000"]),
            AppContact(id: "2", givenName: "John", familyName: "Smith", phoneNumbers: ["5551234"]),
        ]
        XCTAssertEqual(findAppContact(in: contacts, forNumber: "13800138000")?.id, "1")
        XCTAssertEqual(findAppContact(in: contacts, forNumber: "008613800138000")?.id, "1")
        XCTAssertEqual(findAppContact(in: contacts, forNumber: "5551234")?.id, "2")
        XCTAssertNil(findAppContact(in: contacts, forNumber: "13800138001"))
        XCTAssertNil(findAppContact(in: contacts, forNumber: "999"))
    }

    func testCallRecordDecodesLegacyWithoutType() throws {
        // Records saved by v1.1.6 and earlier have no "type" key.
        // They must still load, as this-app outgoing (all they were).
        let legacy = """
        {"id":"\(UUID().uuidString)","number":"13800138000","name":"张三","date":1796646600.0,"isOutgoing":true}
        """.data(using: .utf8)!
        let record = try JSONDecoder().decode(CallRecord.self, from: legacy)
        XCTAssertEqual(record.type, .thisAppOutgoing)
        XCTAssertTrue(record.isOutgoing)
        XCTAssertEqual(record.number, "13800138000")

        // A record with an explicit type round-trips, and the type
        // survives a JSON save/load cycle.
        let missed = CallRecord(number: "13800138001", name: nil, type: .missed)
        let data = try JSONEncoder().encode(missed)
        let restored = try JSONDecoder().decode(CallRecord.self, from: data)
        XCTAssertEqual(restored.type, .missed)
        XCTAssertFalse(restored.isOutgoing)
        XCTAssertEqual(restored.number, "13800138001")
    }

    func testAvatarFileNameSanitisationAndRoundTrip() throws {
        // Identifiers can contain characters that are not safe in a
        // file name; they must be replaced, never passed through.
        XCTAssertEqual(AvatarStore.sanitizedFileName(for: "abc/DEF-123_456"), "abc-DEF-123_456")
        XCTAssertEqual(AvatarStore.sanitizedFileName(for: "a:b*c?d"), "a-b-c-d")
        XCTAssertEqual(AvatarStore.sanitizedFileName(for: ""), "unknown")
        XCTAssertEqual(AvatarStore.sanitizedFileName(for: "plain-id_1"), "plain-id_1")

        // Save/load round-trip in a temporary directory (no real
        // photo library involved).
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("T9AvatarTest-\(UUID().uuidString)")
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]) // fake JPEG header bytes
        AvatarStore.saveJPEGData(jpeg, for: "contact/1", in: dir)
        XCTAssertEqual(AvatarStore.loadData(for: "contact/1", in: dir), jpeg)
        XCTAssertNil(AvatarStore.loadData(for: "other-contact", in: dir))
        AvatarStore.deleteAvatar(for: "contact/1", in: dir)
        XCTAssertNil(AvatarStore.loadData(for: "contact/1", in: dir))
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: - v1.1.8: dual-SIM line selection

    func testLineChoiceAndSlotLabels() {
        XCTAssertEqual(LineChoice.auto.label, "自动")
        XCTAssertEqual(LineChoice.primary.label, "主号")
        XCTAssertEqual(LineChoice.secondary.label, "副卡")
        XCTAssertEqual(LineSlot.primary.label, "主号")
        XCTAssertEqual(LineSlot.secondary.label, "副卡")
    }

    func testEffectiveChoiceOverrideWins() {
        XCTAssertEqual(DualSIMLogic.effectiveChoice(global: .primary, override: .auto), .primary)
        XCTAssertEqual(DualSIMLogic.effectiveChoice(global: .primary, override: .secondary), .secondary)
        XCTAssertEqual(DualSIMLogic.effectiveChoice(global: .auto, override: .auto), .auto)
        XCTAssertEqual(DualSIMLogic.effectiveChoice(global: .secondary, override: .auto), .secondary)
    }

    func testShouldShowSelectorOnlyWithTwoLines() {
        XCTAssertFalse(DualSIMLogic.shouldShowSelector(lineCount: 0))
        XCTAssertFalse(DualSIMLogic.shouldShowSelector(lineCount: 1))
        XCTAssertTrue(DualSIMLogic.shouldShowSelector(lineCount: 2))
        XCTAssertTrue(DualSIMLogic.shouldShowSelector(lineCount: 3))
    }

    func testDefaultMappingAssignsPrimaryThenSecondary() {
        let lines = [
            SIMLine(id: "00000001", carrierName: "中国移动"),
            SIMLine(id: "00000002", carrierName: "中国联通"),
        ]
        XCTAssertEqual(DualSIMLogic.defaultMapping(lines: lines),
                       ["00000001": .primary, "00000002": .secondary])
        XCTAssertEqual(DualSIMLogic.defaultMapping(lines: [lines[0]]),
                       ["00000001": .primary])
        XCTAssertEqual(DualSIMLogic.defaultMapping(lines: []), [:])
    }

    func testResolvedMappingDropsStaleLinesAndFillsRest() {
        let lines = [
            SIMLine(id: "A", carrierName: "中国移动"),
            SIMLine(id: "B", carrierName: "中国联通"),
        ]
        // Stale id "C" is dropped; unmapped line B gets the free slot.
        XCTAssertEqual(DualSIMLogic.resolvedMapping(["A": .secondary, "C": .primary], lines: lines),
                       ["A": .secondary, "B": .primary])
        // Empty stored mapping → defaults.
        XCTAssertEqual(DualSIMLogic.resolvedMapping([:], lines: lines),
                       ["A": .primary, "B": .secondary])
        // Both lines mapped to the same slot: first keeps it, second is fixed.
        XCTAssertEqual(DualSIMLogic.resolvedMapping(["A": .primary, "B": .primary], lines: lines),
                       ["A": .primary, "B": .secondary])
    }

    func testSetSlotSwapsOtherLine() {
        let mapping = ["A": LineSlot.primary, "B": .secondary]
        XCTAssertEqual(DualSIMLogic.mapping(afterSetting: .primary, for: "B", in: mapping),
                       ["A": .secondary, "B": .primary])
        XCTAssertEqual(DualSIMLogic.mapping(afterSetting: .secondary, for: "A", in: mapping),
                       ["A": .secondary, "B": .primary])
        // Setting the slot a line already has changes nothing.
        XCTAssertEqual(DualSIMLogic.mapping(afterSetting: .primary, for: "A", in: mapping), mapping)
    }

    func testDisplayNameUsesCarrierName() {
        let lines = [
            SIMLine(id: "A", carrierName: "中国移动"),
            SIMLine(id: "B", carrierName: "中国联通"),
        ]
        let mapping = ["A": LineSlot.primary, "B": .secondary]
        XCTAssertEqual(DualSIMLogic.displayName(for: .auto, lines: lines, mapping: mapping), "自动")
        XCTAssertEqual(DualSIMLogic.displayName(for: .primary, lines: lines, mapping: mapping), "主号（中国移动）")
        XCTAssertEqual(DualSIMLogic.displayName(for: .secondary, lines: lines, mapping: mapping), "副卡（中国联通）")
        // Line not detected any more → bare slot label, never a crash.
        XCTAssertEqual(DualSIMLogic.displayName(for: .primary, lines: [], mapping: mapping), "主号")
    }

    func testDualSIMPersistenceRoundTrip() {
        let suiteName = "T9DualSIMTest-\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)!
        defer { suite.removePersistentDomain(forName: suiteName) }

        DualSIMStore.saveMapping(["A": .primary, "B": .secondary], to: suite)
        XCTAssertEqual(DualSIMStore.loadMapping(from: suite), ["A": .primary, "B": .secondary])
        DualSIMStore.saveGlobalChoice(.secondary, to: suite)
        XCTAssertEqual(DualSIMStore.loadGlobalChoice(from: suite), .secondary)
        DualSIMStore.saveOverrides(["c1": .primary], to: suite)
        XCTAssertEqual(DualSIMStore.loadOverrides(from: suite), ["c1": .primary])
        DualSIMStore.saveGuidanceShown(["c1", "c2"], to: suite)
        XCTAssertEqual(DualSIMStore.loadGuidanceShown(from: suite), ["c1", "c2"])

        // Missing data falls back to empty defaults, never crashes.
        let fresh = UserDefaults(suiteName: "T9DualSIMTest-\(UUID().uuidString)")!
        XCTAssertEqual(DualSIMStore.loadMapping(from: fresh), [:])
        XCTAssertEqual(DualSIMStore.loadGlobalChoice(from: fresh), .auto)
        XCTAssertEqual(DualSIMStore.loadOverrides(from: fresh), [:])
        XCTAssertEqual(DualSIMStore.loadGuidanceShown(from: fresh), [])
    }

    func testDualSIMStoreChoiceAndGuidance() async {
        let suiteName = "T9DualSIMTest-\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)!
        defer { suite.removePersistentDomain(forName: suiteName) }

        let store = await MainActor.run { DualSIMStore(userDefaults: suite) }
        await MainActor.run {
            // Simulator has no lines: selector hidden, choice is auto.
            XCTAssertFalse(store.hasDualSIM)
            XCTAssertEqual(store.globalChoice, .auto)
            XCTAssertEqual(store.choice(forContactID: "c1"), .auto)
            // Override wins over global; clearing it falls back.
            store.setChoice(.primary, forContactID: "c1")
            store.globalChoice = .secondary
            XCTAssertEqual(store.choice(forContactID: "c1"), .primary)
            store.setChoice(.auto, forContactID: "c1")
            XCTAssertEqual(store.choice(forContactID: "c1"), .secondary)
            // Guidance fires exactly once per contact, only for a
            // specific line.
            XCTAssertFalse(store.consumeGuidance(forContactID: "c1", choice: .auto))
            XCTAssertTrue(store.consumeGuidance(forContactID: "c1", choice: .primary))
            XCTAssertFalse(store.consumeGuidance(forContactID: "c1", choice: .primary))
            XCTAssertTrue(store.consumeGuidance(forContactID: "c2", choice: .secondary))
            // Choices survive a fresh store on the same defaults.
            let reloaded = DualSIMStore(userDefaults: suite)
            XCTAssertEqual(reloaded.globalChoice, .secondary)
            XCTAssertEqual(reloaded.choice(forContactID: "c1"), .secondary)
            XCTAssertFalse(reloaded.consumeGuidance(forContactID: "c1", choice: .primary))
        }
    }

    func testCallRecordSelectedLineRoundTripAndLegacyDecode() throws {
        // Records saved by v1.1.7 and earlier have no "selectedLine" key.
        let legacy = """
        {"id":"\(UUID().uuidString)","number":"13800138000","name":"张三","date":1796646600.0,"type":"thisAppOutgoing"}
        """.data(using: .utf8)!
        let old = try JSONDecoder().decode(CallRecord.self, from: legacy)
        XCTAssertEqual(old.selectedLine, .auto)

        // A record with an explicit line round-trips.
        let record = CallRecord(number: "13800138000", name: "张三", selectedLine: .primary)
        let restored = try JSONDecoder().decode(CallRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(restored.selectedLine, .primary)
        XCTAssertEqual(restored.number, "13800138000")
    }

    // MARK: - v1.1.9: dual-SIM copy states the iOS limit

    func testDualSIMTemporaryStrategyCopyMentionsIOSLimit() {
        // The shared notice must say, in so many words, that this is
        // a temporary workaround forced by iOS — never that the app
        // can force a line.
        let notice = DualSIMCopy.temporaryStrategyNotice
        XCTAssertTrue(notice.contains("iOS"))
        XCTAssertTrue(notice.contains("临时方案"))
        XCTAssertTrue(notice.contains("尚未开放"))
        XCTAssertTrue(notice.contains("无法在拨号时直接指定"))
        XCTAssertTrue(notice.contains("无法强制"))
        XCTAssertFalse(notice.contains("一定会用这张卡"))
    }

    // MARK: - v1.1.9: avatar crop geometry

    /// A solid-colour test image of the given size (points).
    private func solidImage(width: CGFloat, height: CGFloat) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        return renderer.image { _ in UIColor.red.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: width, height: height)) }
    }

    func testCropBaseScaleFillsSquare() {
        // Wide image: height is the limiting side.
        XCTAssertEqual(AvatarCropGeometry.baseScale(imageSize: CGSize(width: 400, height: 200), cropSize: 200), 1.0, accuracy: 0.0001)
        // Tall image: width is the limiting side.
        XCTAssertEqual(AvatarCropGeometry.baseScale(imageSize: CGSize(width: 200, height: 400), cropSize: 200), 1.0, accuracy: 0.0001)
        // Small square image must be scaled up to cover the square.
        XCTAssertEqual(AvatarCropGeometry.baseScale(imageSize: CGSize(width: 100, height: 100), cropSize: 200), 2.0, accuracy: 0.0001)
        // Degenerate inputs never crash or return 0.
        XCTAssertEqual(AvatarCropGeometry.baseScale(imageSize: .zero, cropSize: 200), 1.0, accuracy: 0.0001)
    }

    func testCropScaleClamping() {
        // Below the base scale snaps up; above 4x snaps down.
        XCTAssertEqual(AvatarCropGeometry.clampedScale(0.5, baseScale: 1), 1.0, accuracy: 0.0001)
        XCTAssertEqual(AvatarCropGeometry.clampedScale(5, baseScale: 1), 4.0, accuracy: 0.0001)
        XCTAssertEqual(AvatarCropGeometry.clampedScale(2.5, baseScale: 1), 2.5, accuracy: 0.0001)
        XCTAssertEqual(AvatarCropGeometry.clampedScale(8, baseScale: 2), 8.0, accuracy: 0.0001)
    }

    func testCropOffsetClamping() {
        // 400x200 image at scale 1 in a 200 crop square: horizontal
        // slack is (400-200)/2 = 100, vertical slack is 0.
        let size = CGSize(width: 400, height: 200)
        XCTAssertEqual(AvatarCropGeometry.maxOffset(imageSize: size, scale: 1, cropSize: 200),
                       CGSize(width: 100, height: 0))
        XCTAssertEqual(AvatarCropGeometry.clampedOffset(CGSize(width: 150, height: 50), imageSize: size, scale: 1, cropSize: 200),
                       CGSize(width: 100, height: 0))
        XCTAssertEqual(AvatarCropGeometry.clampedOffset(CGSize(width: -150, height: -50), imageSize: size, scale: 1, cropSize: 200),
                       CGSize(width: -100, height: 0))
        XCTAssertEqual(AvatarCropGeometry.clampedOffset(CGSize(width: 50, height: 0), imageSize: size, scale: 1, cropSize: 200),
                       CGSize(width: 50, height: 0))
        // Zooming in opens up slack on both axes.
        XCTAssertEqual(AvatarCropGeometry.maxOffset(imageSize: size, scale: 2, cropSize: 200),
                       CGSize(width: 300, height: 100))
    }

    func testCropDrawRectIsCentredAtZeroOffset() {
        // No offset: the image is centred in the crop square.
        let rect = AvatarCropGeometry.drawRect(imageSize: CGSize(width: 400, height: 200), scale: 1, offset: .zero, cropSize: 200)
        XCTAssertEqual(rect, CGRect(x: -100, y: 0, width: 400, height: 200))
        // An offset shifts the draw rect by exactly that amount.
        let shifted = AvatarCropGeometry.drawRect(imageSize: CGSize(width: 400, height: 200), scale: 1, offset: CGSize(width: 100, height: 0), cropSize: 200)
        XCTAssertEqual(shifted, CGRect(x: 0, y: 0, width: 400, height: 200))
    }

    func testCropRenderProducesSquareImage() {
        let image = solidImage(width: 400, height: 200)
        // Centred crop of a wide image.
        let centred = AvatarCropGeometry.renderedCrop(from: image, scale: 1, offset: .zero, cropSize: 200)
        XCTAssertNotNil(centred)
        XCTAssertEqual(centred?.size, CGSize(width: 200, height: 200))
        // Dragged to the edge still renders a full square.
        let edged = AvatarCropGeometry.renderedCrop(from: image, scale: 1, offset: CGSize(width: 100, height: 0), cropSize: 200)
        XCTAssertNotNil(edged)
        XCTAssertEqual(edged?.size, CGSize(width: 200, height: 200))
        // Zoomed-in render also works.
        let zoomed = AvatarCropGeometry.renderedCrop(from: image, scale: 2, offset: CGSize(width: 50, height: 25), cropSize: 200)
        XCTAssertNotNil(zoomed)
        XCTAssertEqual(zoomed?.size, CGSize(width: 200, height: 200))
        // Degenerate input returns nil instead of crashing.
        XCTAssertNil(AvatarCropGeometry.renderedCrop(from: image, scale: 1, offset: .zero, cropSize: 0))
    }

    // MARK: - Long-press copy (T9 result rows)

    func testCopyName() {
        let contact = AppContact(id: "1", givenName: "小龙", familyName: "李", phoneNumbers: ["13800138000"])
        XCTAssertEqual(T9CopyText.name(for: contact), "李小龙")
    }

    func testCopyNumberUsesPrimaryNumber() {
        // The row dials the primary (first) number, so the copied
        // number must be exactly that — not the second number.
        let contact = AppContact(id: "1", givenName: "小龙", familyName: "李",
                                 phoneNumbers: ["13800138000", "13900139000"])
        XCTAssertEqual(T9CopyText.number(for: contact), "13800138000")
    }

    func testCopyNameAndNumber() {
        let contact = AppContact(id: "1", givenName: "小龙", familyName: "李", phoneNumbers: ["13800138000"])
        XCTAssertEqual(T9CopyText.nameAndNumber(for: contact), "李小龙 13800138000")
    }

    func testCopyNameAndNumberMultiNumber() {
        let contact = AppContact(id: "1", givenName: "小龙", familyName: "李",
                                 phoneNumbers: ["13800138000", "13900139000"])
        XCTAssertEqual(T9CopyText.nameAndNumber(for: contact), "李小龙 13800138000")
    }

    func testCopyEmptyNameFallback() {
        // No name: the displayed name falls back to the number, and
        // name+number must not duplicate the number.
        let contact = AppContact(id: "1", givenName: "", familyName: "", phoneNumbers: ["13800138000"])
        XCTAssertEqual(T9CopyText.name(for: contact), "13800138000")
        XCTAssertEqual(T9CopyText.number(for: contact), "13800138000")
        XCTAssertEqual(T9CopyText.nameAndNumber(for: contact), "13800138000")
    }

    func testCopyNoNameNoNumber() {
        let contact = AppContact(id: "1", givenName: "", familyName: "", phoneNumbers: [])
        XCTAssertEqual(T9CopyText.name(for: contact), "未知联系人")
        XCTAssertEqual(T9CopyText.number(for: contact), "")
        XCTAssertEqual(T9CopyText.nameAndNumber(for: contact), "未知联系人")
    }
}
