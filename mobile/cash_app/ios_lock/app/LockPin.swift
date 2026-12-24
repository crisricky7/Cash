import CommonCrypto
import Foundation

/// The adult's PIN. A child cannot try every PIN.
extension Lock {
  func setPin(_ pin: String) {
    var salt = Data(count: 16)
    _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
    defaults.set(salt, forKey: "pinSalt")
    defaults.set(Lock.hash(pin, salt), forKey: "pinHash")
    defaults.removeObject(forKey: "pinFailures")
    defaults.removeObject(forKey: "pinWaitUntil")
    apply()
  }

  /// Returns nil when the PIN is right, or the reason to show.
  func checkPin(_ pin: String, now: Date = Date()) -> String? {
    let wait = defaults.double(forKey: "pinWaitUntil") - now.timeIntervalSince1970
    if wait > 0 { return "Demasiados intentos. Espera \(Int(wait / 60) + 1) min." }
    if let salt = defaults.data(forKey: "pinSalt"), Lock.hash(pin, salt) == defaults.string(forKey: "pinHash") {
      defaults.removeObject(forKey: "pinFailures")
      defaults.removeObject(forKey: "pinWaitUntil")
      return nil
    }
    let failures = defaults.integer(forKey: "pinFailures") + 1
    defaults.set(failures, forKey: "pinFailures")
    if failures >= 5 {
      defaults.set(now.timeIntervalSince1970 + Double(min(failures - 4, 30)) * 60, forKey: "pinWaitUntil")
    }
    return "El PIN no es correcto."
  }

  private static func hash(_ pin: String, _ salt: Data) -> String {
    var key = [UInt8](repeating: 0, count: 32)
    let salt = [UInt8](salt)
    CCKeyDerivationPBKDF(
      CCPBKDFAlgorithm(kCCPBKDF2), pin, pin.utf8.count, salt, salt.count,
      CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 50_000, &key, key.count)
    return Data(key).base64EncodedString()
  }
}
