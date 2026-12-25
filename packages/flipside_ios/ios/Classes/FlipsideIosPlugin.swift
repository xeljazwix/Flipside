import Flutter
import UIKit

/// Registers every `com.flipside/...` channel. Each one matches a Kotlin file
/// of the Android app (MainActivity, AudioTools, AudioOutput, ...).
public class FlipsideIosPlugin: NSObject, FlutterPlugin {
  // Kept for the life of the app: channels hold their handlers weakly or not
  // at all, and pickers and observers must outlive a single call.
  private static var handlers: [AnyObject] = []

  public static func register(with registrar: FlutterPluginRegistrar) {
    let messenger = registrar.messenger()

    func method(_ name: String, _ handler: FlipsideMethodHandler) {
      let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
      channel.setMethodCallHandler { call, result in handler.handle(call, result: result) }
      handlers.append(handler)
      handlers.append(channel)
    }
    func events(_ name: String, _ handler: NSObject & FlutterStreamHandler) {
      let channel = FlutterEventChannel(name: name, binaryMessenger: messenger)
      channel.setStreamHandler(handler)
      handlers.append(handler)
      handlers.append(channel)
    }

    let output = AudioOutput()
    method("com.flipside/auth", WebCookies())
    method("com.flipside/audio", AudioTools())
    method("com.flipside/output_actions", output)
    method("com.flipside/icon", AppIcons())
    method("com.flipside/display", DisplayInfo())
    method("com.flipside/app", AppDetails())
    method("com.flipside/files", FileTools())
    method("com.flipside/images", ImageTools())
    events("com.flipside/output", output)
    events("com.flipside/volume", VolumeWatcher())
  }
}

protocol FlipsideMethodHandler: AnyObject {
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult)
}

extension FlutterMethodCall {
  func argument<T>(_ key: String) -> T? {
    (arguments as? [String: Any])?[key] as? T
  }
}

enum Screen {
  static var window: UIWindow? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    return scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
  }

  /// The controller to present from: whatever is on top right now.
  static var top: UIViewController? {
    var controller = window?.rootViewController
    while let next = controller?.presentedViewController, !next.isBeingDismissed {
      controller = next
    }
    return controller
  }
}
