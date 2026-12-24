import Flutter
import UIKit

/// Home Screen icon variants: alternate icons of the asset catalog, named
/// `AppIcon-<variant>`. Classic is the app's main icon.
final class AppIcons: FlipsideMethodHandler {
  private static let prefix = "AppIcon-"

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let app = UIApplication.shared
    switch call.method {
    case "current":
      let name = app.alternateIconName ?? ""
      result(name.hasPrefix(AppIcons.prefix) ? String(name.dropFirst(AppIcons.prefix.count)) : "Classic")
    case "set":
      guard let variant: String = call.argument("variant"), app.supportsAlternateIcons else {
        result(FlutterError(code: "unsupported", message: "Icons cannot be changed here", details: nil))
        return
      }
      let name = variant == "Classic" ? nil : AppIcons.prefix + variant
      if app.alternateIconName == name {
        result(nil)
        return
      }
      app.setAlternateIconName(name) { error in
        DispatchQueue.main.async {
          if let error = error {
            result(FlutterError(code: "icon_failed", message: error.localizedDescription, details: nil))
          } else {
            result(nil)
          }
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

final class DisplayInfo: FlipsideMethodHandler {
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "cornerRadius":
      result(cornerRadius())
    case "highRefresh":
      // ProMotion is on through CADisableMinimumFrameDurationOnPhone.
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// UIKit has no public call for it. The key is checked first: asking for one
  /// that does not exist would end the app.
  private func cornerRadius() -> Double {
    guard let screen = Screen.window?.windowScene?.screen else { return 0 }
    let key = ["_display", "Corner", "Radius"].joined()
    guard screen.responds(to: NSSelectorFromString(key)) else { return 0 }
    return (screen.value(forKey: key) as? NSNumber)?.doubleValue ?? 0
  }
}

/// App version and phone details for the About page and bug reports, and the
/// way to the app's own page in Settings.
final class AppDetails: FlipsideMethodHandler {
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "info":
      let info = Bundle.main.infoDictionary ?? [:]
      result([
        "version": info["CFBundleShortVersionString"] as? String ?? "?",
        "build": info["CFBundleVersion"] as? String ?? "?",
        "manufacturer": "Apple",
        "model": AppDetails.model,
        "ios": UIDevice.current.systemVersion,
      ])
    case "openSettings":
      guard let url = URL(string: UIApplication.openSettingsURLString) else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { result($0) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Such as "iPhone17,1".
  private static var model: String {
    if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
    var size = 0
    sysctlbyname("hw.machine", nil, &size, nil, 0)
    guard size > 0 else { return "iPhone" }
    var bytes = [CChar](repeating: 0, count: size)
    sysctlbyname("hw.machine", &bytes, &size, nil, 0)
    return String(cString: bytes)
  }
}
