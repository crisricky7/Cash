import DeviceActivity
import Foundation

/// iOS runs this when the minutes end, even if the app is closed.
class LockMonitor: DeviceActivityMonitor {
  override func intervalDidEnd(for activity: DeviceActivityName) {
    super.intervalDidEnd(for: activity)
    // It can also be called when another time replaces this one, and then the new end is still far.
    Lock.shared.apply(now: Date().addingTimeInterval(5))
  }
}
