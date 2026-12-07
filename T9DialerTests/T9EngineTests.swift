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
        XCTAssertEqual(AppVersion.format(shortVersion: "1.1.3", build: "3"), "v1.1.3 (3)")
        XCTAssertEqual(AppVersion.format(shortVersion: "1.0", build: "1"), "v1.0 (1)")
        // The runtime version string is never empty and always starts
        // with "v" (in the app it reads the bundle: "v1.1.3 (3)").
        XCTAssertTrue(AppVersion.displayString().hasPrefix("v"))
    }
}
