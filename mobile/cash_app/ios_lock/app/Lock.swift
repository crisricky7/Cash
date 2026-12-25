import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

/// The lock's state and what it does to the device. The app and its monitor extension share this file and, through the app group, the state.
/// iOS keeps the lock in place while the app is closed or without a connection.
struct Lock {
  static let activity = DeviceActivityName("minutes")

  /// Apple refuses to watch less than 15 minutes, so a shorter time starts in the past. What matters is when it ends.
  static let shortestInterval: TimeInterval = 16 * 60

  static let shared = Lock(defaults: UserDefaults(suiteName: "group.\(appId)")!)

  /// The extension's identifier is the app's with one more part.
  private static var appId: String {
    let id = Bundle.main.bundleIdentifier!
    return id.hasSuffix(".monitor") ? String(id.dropLast(".monitor".count)) : id
  }

  let defaults: UserDefaults

  var isConfigured: Bool { defaults.string(forKey: "pinHash") != nil }

  /// Until when the child is using their minutes.
  var endsAt: Date { Date(timeIntervalSince1970: defaults.double(forKey: "endsAt")) }

  var allowed: FamilyActivitySelection {
    guard let data = defaults.data(forKey: "allowed"),
      let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)
    else { return FamilyActivitySelection(includeEntireCategory: true) }
    return selection
  }

  func isOpen(at now: Date) -> Bool { !isConfigured || now < endsAt }

  func apply(now: Date = Date()) {
    let store = ManagedSettingsStore(named: .init("lock"))
    guard isConfigured else { return store.clearAllSettings() }
    store.application.denyAppRemoval = true
    // Otherwise, changing the clock would give more minutes.
    store.dateAndTime.requireAutomaticDateAndTime = true
    let isOpen = isOpen(at: now)
    store.shield.applicationCategories = isOpen ? nil : .all(except: allowed.applicationTokens)
    store.shield.webDomainCategories = isOpen ? nil : .all()
  }

  /// Opens the other apps until a time, or locks them now. If iOS cannot watch the time, they stay locked.
  func setEndsAt(_ date: Date, now: Date = Date()) throws {
    // Each answer from the server moves the end a little. Those changes do not matter.
    if date > now, endsAt > now, abs(date.timeIntervalSince(endsAt)) < 3 { return }
    let center = DeviceActivityCenter()
    // Saved first: stopping an activity can call the extension.
    defaults.set(date.timeIntervalSince1970, forKey: "endsAt")
    defer { apply(now: now) }
    center.stopMonitoring([Lock.activity])
    guard isConfigured, date > now else { return }
    do {
      try center.startMonitoring(Lock.activity, during: Lock.schedule(until: date, now: now))
    } catch {
      defaults.set(0, forKey: "endsAt")
      throw error
    }
  }

  static func schedule(until end: Date, now: Date) -> DeviceActivitySchedule {
    let calendar = Calendar(identifier: .gregorian)
    let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
    // Parts of a second are lost, so the end is rounded up.
    let end = Date(timeIntervalSince1970: end.timeIntervalSince1970.rounded(.up))
    let start = min(now, end.addingTimeInterval(-shortestInterval))
    return DeviceActivitySchedule(
      intervalStart: calendar.dateComponents(parts, from: start),
      intervalEnd: calendar.dateComponents(parts, from: end),
      repeats: false)
  }

  func turnOff() {
    for key in ["pinHash", "pinSalt", "pinFailures", "pinWaitUntil", "endsAt", "allowed"] {
      defaults.removeObject(forKey: key)
    }
    DeviceActivityCenter().stopMonitoring([Lock.activity])
    apply()
  }
}
