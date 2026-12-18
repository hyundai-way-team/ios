import XCTest
@testable import Way
import WayDomain

final class ContactNameTests: XCTestCase {
  func testHangulNamesAreJoined_otherNamesKeepTheirSpaces() {
    XCTAssertEqual("이서연", ContactPicker.displayName("이 서연"))
    XCTAssertEqual("김민준", ContactPicker.displayName(" 김 민준 "))
    XCTAssertEqual("John Smith", ContactPicker.displayName("John Smith"))
    XCTAssertEqual("Kim 민준", ContactPicker.displayName("Kim 민준"))
    XCTAssertEqual("서연", Contact(id: "1", name: ContactPicker.displayName("이 서연"), phone: "").callName)
  }
}
