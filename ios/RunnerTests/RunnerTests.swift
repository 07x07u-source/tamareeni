import XCTest
import UserNotifications
@testable import Runner

final class RunnerTests: XCTestCase {
  func testSundayAndMondayStayInTrainingZone() {
    for (iso, apple) in [(7, 1), (1, 2), (6, 7)] {
      let event: [String: Any] = ["weekday": iso, "hour": 18, "minute": 30, "zone": "Asia/Riyadh"]
      let trigger = LocalReminders.trigger(event)
      XCTAssertEqual(trigger?.dateComponents.weekday, apple)
      XCTAssertEqual(trigger?.dateComponents.timeZone?.identifier, "Asia/Riyadh")
      XCTAssertEqual(trigger?.repeats, true)
    }
  }

  func testOneShotDoesNotRepeat() {
    let event = ["at": NSNumber(value: 2_000_000_000_000 as Int64)]
    let trigger = LocalReminders.trigger(event)
    XCTAssertEqual(trigger?.repeats, false)
    XCTAssertEqual(trigger?.nextTriggerDate()?.timeIntervalSince1970, 2_000_000_000)
    XCTAssertNil(LocalReminders.trigger(["weekday": 9]))
  }
}
