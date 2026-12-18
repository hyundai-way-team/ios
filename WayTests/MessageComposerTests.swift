import UIKit
import UserNotifications
import XCTest
@testable import Way
import WayData
import WayDomain

@MainActor
final class MessageComposerTests: XCTestCase {
  private let text = OutgoingText(passenger: Contact(id: "c1", name: "이서연", phone: "010-0000-1234"), body: "출발했어요", link: "https://way.example/p/1")

  func testStartedFromCarPlay_withoutPhoneScreenInFront_postsNotification() {
    var posted: [UNNotificationRequest] = []
    let composer = MessageComposer(messenger: PhoneMessenger(), phoneTop: { nil }, post: { posted.append($0) })
    composer.present(text)
    XCTAssertEqual(1, posted.count)
    XCTAssertEqual(MessageComposer.departureKind, posted.first?.content.userInfo[MessageComposer.kindKey] as? String)
    XCTAssertEqual("출발 문자를 보내 주세요", posted.first?.content.title)
    XCTAssertEqual("서연 님에게 실시간 위치 링크를 보내려면 눌러 주세요.", posted.first?.content.body)
  }

  func testPhoneScreenInFront_opensComposerWithoutNotification() {
    var posted = 0
    let top = UIViewController()
    let composer = MessageComposer(messenger: PhoneMessenger(), phoneTop: { top }, post: { _ in posted += 1 })
    composer.present(text)
    XCTAssertEqual(0, posted)
  }

  func testNotificationOpened_beforePhoneScreenIsActive_doesNotNotifyAgain() {
    var posted = 0
    let composer = MessageComposer(messenger: PhoneMessenger(), phoneTop: { nil }, post: { _ in posted += 1 })
    composer.notificationOpened(kind: MessageComposer.departureKind)
    XCTAssertEqual(0, posted, "알림을 누른 뒤에는 휴대폰 화면이 켜지기를 기다려요")
  }
}
