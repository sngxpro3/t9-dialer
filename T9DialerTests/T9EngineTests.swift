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
}
