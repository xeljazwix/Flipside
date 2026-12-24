import AVFoundation
import AVKit
import Flutter
import UIKit

/// Where the music plays: streams the current output whenever the route
/// changes, opens the system's AirPlay and Bluetooth picker, and follows the
/// song's sample rate on a USB DAC.
final class AudioOutput: NSObject, FlutterStreamHandler, FlipsideMethodHandler {
  private var events: FlutterEventSink?
  private var observers: [NSObjectProtocol] = []
  private var picker: AVRoutePickerView?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.events = events
    let center = NotificationCenter.default
    for name in [
      AVAudioSession.routeChangeNotification,
      AVAudioSession.spatialPlaybackCapabilitiesChangedNotification,
      UIApplication.didBecomeActiveNotification,
    ] {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.send() })
    }
    send()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    for observer in observers { NotificationCenter.default.removeObserver(observer) }
    observers = []
    events = nil
    return nil
  }

  private func send() {
    events?(state())
  }

  private func kind(_ port: AVAudioSession.Port) -> String {
    switch port {
    case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP: return "bluetooth"
    case .headphones, .lineOut: return "wired"
    case .usbAudio: return "usb"
    case .HDMI: return "hdmi"
    case .airPlay: return "airplay"
    case .carAudio: return "carplay"
    default: return "phone"
    }
  }

  private func state() -> [String: Any] {
    let session = AVAudioSession.sharedInstance()
    let outputs = session.currentRoute.outputs
    let devices: [[String: String]] = outputs.map { port -> [String: String] in
      let kind = self.kind(port.portType)
      // "Speaker" says less than Flipside's own "This iPhone".
      return kind == "phone" ? ["kind": kind] : ["kind": kind, "name": port.portName]
    }
    let current: String = devices.first?["kind"] ?? "phone"
    var out: [String: Any] = [
      "kind": current,
      "devices": devices,
      "systemSampleRate": Int(session.sampleRate),
      "sdk": 0,
    ]
    if let name = devices.first?["name"] { out["name"] = name }
    if let usb = usbStatus() { out["usb"] = usb }
    let spatial = outputs.contains { $0.isSpatialAudioEnabled }
    let decoders: [String] = spatial ? ["Dolby Atmos"] : []
    let dolby: [String: Any] = [
      "supported": spatial,
      "decoders": decoders,
      "passthrough": [String](),
      "oemDolby": false,
      "spatializerAvailable": spatial,
      "spatializerEnabled": spatial,
      "canSpatialize": spatial,
      "headTracking": false,
    ]
    out["dolby"] = dolby
    return out
  }

  private func usbStatus() -> [String: Any]? {
    let session = AVAudioSession.sharedInstance()
    guard let port = session.currentRoute.outputs.first(where: { $0.portType == .usbAudio }) else { return nil }
    let rate = Int(session.sampleRate)
    return [
      "name": port.portName,
      "sampleRates": [rate],
      "encodings": [String](),
      // iOS always mixes, so it follows the rate but never promises untouched bits.
      "bitPerfectSupported": false,
      "bitPerfectActive": false,
      "mixerSampleRate": rate,
    ]
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "openSwitcher":
      result(openPicker())
    case "openBluetooth":
      open("App-Prefs:Bluetooth", result)
    case "openSoundSettings":
      open("App-Prefs:Sounds", result)
    case "configureUsbDac":
      configureUsb(call)
      result(usbStatus())
    case "usbDacStatus":
      result(usbStatus())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func configureUsb(_ call: FlutterMethodCall) {
    let session = AVAudioSession.sharedInstance()
    let enabled: Bool = call.argument("enabled") ?? false
    let match: Bool = call.argument("matchSampleRate") ?? true
    let target = (call.argument("targetSampleRate") as NSNumber?)?.doubleValue
    // 0 gives the choice back to iOS. "Highest" asks for more than any DAC
    // has, and iOS settles on the closest rate it offers.
    var rate = 0.0
    if enabled && usbStatus() != nil {
      rate = match ? (target ?? 0) : 768_000
    }
    do {
      try session.setPreferredSampleRate(rate)
    } catch {
      NSLog("[Flipside] sample rate %.0f not set: %@", rate, error.localizedDescription)
    }
  }

  /// The system sheet with AirPlay speakers and Bluetooth devices only opens
  /// from its own button, so Flipside keeps one out of sight and presses it.
  private func openPicker() -> Bool {
    guard let window = Screen.window else { return false }
    if picker?.window == nil {
      picker?.removeFromSuperview()
      let view = AVRoutePickerView(frame: CGRect(x: -200, y: -200, width: 40, height: 40))
      view.prioritizesVideoDevices = false
      window.addSubview(view)
      picker = view
    }
    guard let button = picker?.subviews.compactMap({ $0 as? UIButton }).first else { return false }
    button.sendActions(for: .touchUpInside)
    return true
  }

  private func open(_ address: String, _ result: @escaping FlutterResult) {
    guard let url = URL(string: address) else {
      result(false)
      return
    }
    UIApplication.shared.open(url, options: [:]) { result($0) }
  }
}
