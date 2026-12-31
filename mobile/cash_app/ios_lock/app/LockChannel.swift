import FamilyControls
import Flutter
import SwiftUI
import UIKit

/// Connects the lock to lib/device_lock.dart.
class LockChannel: NSObject, FlutterPlugin {
  private let lock = Lock.shared

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "cash/device_lock", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(LockChannel(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "status":
      result([
        "configured": lock.isConfigured,
        "permission": AuthorizationCenter.shared.authorizationStatus == .approved,
        // iOS does not tell which apps they are, only how many.
        "allowed": [String](),
        "allowedCount": lock.allowed.applicationTokens.count,
      ])
    case "setPin":
      lock.setPin(arguments["pin"] as! String)
      result(nil)
    case "checkPin":
      result(lock.checkPin(arguments["pin"] as! String))
    case "setEndsAt":
      do {
        let millis = (arguments["millis"] as! NSNumber).doubleValue
        try lock.setEndsAt(Date(timeIntervalSince1970: millis / 1000))
        result(nil)
      } catch {
        result(FlutterError(
          code: "lock", message: "iOS no pudo medir el tiempo, así que las demás apps siguen bloqueadas.",
          details: error.localizedDescription))
      }
    case "openPermission": askPermission(result)
    case "chooseAllowed": chooseAllowed(result)
    // The PIN does not open anything outside the app on iOS.
    case "lockNow": result(nil)
    case "turnOff":
      lock.turnOff()
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func askPermission(_ result: @escaping FlutterResult) {
    Task { @MainActor in
      do {
        // As a child, so that turning it off also needs an adult of the family.
        try await AuthorizationCenter.shared.requestAuthorization(for: .child)
        self.lock.apply()
        result(nil)
      } catch {
        result(FlutterError(code: "lock", message: LockChannel.explain(error), details: error.localizedDescription))
      }
    }
  }

  private static func explain(_ error: Error) -> String {
    switch error as? FamilyControlsError {
    case .invalidAccountType:
      return "Este dispositivo no usa una cuenta infantil. Añade a tu hijo o hija a En familia con su propia cuenta de Apple."
    case .authorizationCanceled: return "No se dio el permiso."
    case .networkError: return "Hace falta conexión a internet para dar el permiso."
    case .authorizationConflict: return "Otra app de control parental ya usa este permiso. Quítaselo primero."
    case .authenticationMethodUnavailable: return "Este dispositivo necesita un código de desbloqueo."
    default: return "iOS no pudo dar el permiso. Inténtalo de nuevo."
    }
  }

  private func chooseAllowed(_ result: @escaping FlutterResult) {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    guard let root = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else { return result(nil) }
    let picker = AllowedAppsPicker(selection: lock.allowed) { selection in
      if let selection, let data = try? JSONEncoder().encode(selection) {
        self.lock.defaults.set(data, forKey: "allowed")
        self.lock.apply()
      }
      root.dismiss(animated: true) { result(nil) }
    }
    let controller = UIHostingController(rootView: picker)
    // Only the buttons close it, so the app always gets an answer.
    controller.isModalInPresentation = true
    root.present(controller, animated: true)
  }
}

/// The text in the language that lib/language.dart saved. The app translates the other ones when it shows them.
private func say(_ spanish: String, _ english: String) -> String {
  UserDefaults.standard.string(forKey: "flutter.cash_language") == "en" ? english : spanish
}

private struct AllowedAppsPicker: View {
  @State var selection: FamilyActivitySelection
  /// Gets nil when nothing changes.
  let onClose: (FamilyActivitySelection?) -> Void

  var body: some View {
    NavigationStack {
      FamilyActivityPicker(selection: $selection)
        .navigationTitle(say("Siempre permitidas", "Always allowed"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(say("Cancelar", "Cancel")) { onClose(nil) } }
          ToolbarItem(placement: .confirmationAction) { Button(say("Guardar", "Save")) { onClose(selection) } }
        }
    }
  }
}
