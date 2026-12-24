import DeviceActivity
import XCTest

@testable import Runner

/// What a simulator can check. Blocking other apps needs a real device in a family.
class LockTests: XCTestCase {
  private var defaults: UserDefaults!
  private var lock: Lock!
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  override func setUp() {
    defaults = UserDefaults(suiteName: "lock-tests")
    defaults.removePersistentDomain(forName: "lock-tests")
    lock = Lock(defaults: defaults)
  }

  private func date(_ parts: DateComponents) -> Date { Calendar(identifier: .gregorian).date(from: parts)! }

  func testAShortTimeIsWatchedFromThePast() {
    let end = now.addingTimeInterval(5 * 60 + 0.4)
    let schedule = Lock.schedule(until: end, now: now)
    XCTAssertEqual(date(schedule.intervalEnd), now.addingTimeInterval(5 * 60 + 1))
    XCTAssertEqual(date(schedule.intervalEnd).timeIntervalSince(date(schedule.intervalStart)), 16 * 60)
    XCTAssertFalse(schedule.repeats)
  }

  func testALongTimeIsWatchedFromNow() {
    let schedule = Lock.schedule(until: now.addingTimeInterval(3 * 3600), now: now)
    XCTAssertEqual(date(schedule.intervalStart), now)
    XCTAssertEqual(date(schedule.intervalEnd), now.addingTimeInterval(3 * 3600))
  }

  func testOtherAppsOpenOnlyWhileMinutesAreUsed() {
    XCTAssertTrue(lock.isOpen(at: now))
    lock.setPin("2468")
    XCTAssertFalse(lock.isOpen(at: now))
    defaults.set(now.timeIntervalSince1970 + 60, forKey: "endsAt")
    XCTAssertTrue(lock.isOpen(at: now))
    XCTAssertFalse(lock.isOpen(at: now.addingTimeInterval(60)))
    lock.turnOff()
    XCTAssertTrue(lock.isOpen(at: now.addingTimeInterval(60)))
  }

  /// Without Apple's permission iOS may refuse to watch the time. The apps must not stay open then.
  func testItNeverStaysOpenWithoutSomeoneWatching() {
    lock.setPin("2468")
    do {
      try lock.setEndsAt(Date().addingTimeInterval(600))
      XCTAssertFalse(DeviceActivityCenter().activities.isEmpty)
    } catch {
      XCTAssertFalse(lock.isOpen(at: Date()))
    }
  }

  func testThePinCannotBeGuessed() {
    lock.setPin("2468")
    XCTAssertNil(lock.checkPin("2468", now: now))
    for _ in 1...5 { XCTAssertEqual(lock.checkPin("0000", now: now), "El PIN no es correcto.") }
    XCTAssertEqual(lock.checkPin("2468", now: now), "Demasiados intentos. Espera 2 min.")
    XCTAssertNil(lock.checkPin("2468", now: now.addingTimeInterval(61)))
  }
}
