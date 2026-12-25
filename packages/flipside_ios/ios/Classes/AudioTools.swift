import AVFoundation
import Flutter
import MediaPlayer
import Network

/// Audio helpers for the player: whether the network is metered, the phone's
/// volume, and where sound starts and ends in a downloaded track.
final class AudioTools: FlipsideMethodHandler {
  private let network = NWPathMonitor()
  private var metered = false
  private let worker = DispatchQueue(label: "com.flipside.audio-tools", qos: .utility)

  init() {
    network.pathUpdateHandler = { [weak self] path in
      let expensive = path.isExpensive || path.isConstrained
      DispatchQueue.main.async { self?.metered = expensive }
    }
    network.start(queue: worker)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isMetered":
      result(metered)
    case "getVolume":
      result(["value": SystemVolume.steps, "min": 0, "max": SystemVolume.max])
    case "setVolume":
      let ratio: Double = call.argument("ratio") ?? 0.5
      SystemVolume.set(Float(min(max(ratio, 0), 1)))
      result(Int((ratio * Double(SystemVolume.max)).rounded()))
    case "analyzeSilence":
      let address: String = call.argument("url") ?? ""
      let durationMs = (call.argument("durationMs") as NSNumber?)?.doubleValue ?? 0
      // Only files on the phone can be decoded ahead of playback on iOS. The
      // player asks again once a streamed song is in the cache.
      guard address.hasPrefix("file://"), durationMs > 0 else {
        result(nil)
        return
      }
      let file = String(address.dropFirst("file://".count))
      worker.async {
        let bounds = SilenceFinder.analyze(URL(fileURLWithPath: file), durationMs: durationMs)
        DispatchQueue.main.async { result(bounds) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

/// The phone's volume in 0...100. iOS has no call to set it; the slider of a
/// system volume view does, and having one on screen (invisible) also keeps
/// the system's volume bar from covering Flipside's own.
enum SystemVolume {
  static let max = 100
  private static var view: MPVolumeView?

  static var steps: Int {
    Int((AVAudioSession.sharedInstance().outputVolume * Float(max)).rounded())
  }

  private static func findSlider() -> UISlider? {
    if view?.window == nil, let window = Screen.window {
      view?.removeFromSuperview()
      let v = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 120, height: 40))
      v.alpha = 0.01
      v.isUserInteractionEnabled = false
      v.accessibilityElementsHidden = true
      window.addSubview(v)
      view = v
    }
    return view?.subviews.compactMap { $0 as? UISlider }.first
  }

  static func set(_ value: Float) {
    let existed = view?.window != nil
    guard let slider = findSlider() else { return }
    if existed {
      slider.value = value
    } else {
      // A new volume view ignores its slider until it has settled in.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { slider.value = value }
    }
  }
}

/// Streams the volume, so the player can pause when it is turned all the way
/// down and its volume bar follows the side buttons.
final class VolumeWatcher: NSObject, FlutterStreamHandler {
  private var observation: NSKeyValueObservation?
  private var last = -1

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    last = SystemVolume.steps
    events(last)
    observation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, _ in
      DispatchQueue.main.async {
        guard let self = self, self.observation != nil else { return }
        let value = SystemVolume.steps
        if value == self.last { return }
        self.last = value
        events(value)
      }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    observation?.invalidate()
    observation = nil
    return nil
  }
}

/// Decodes the first and last seconds of a file and finds where it is louder
/// than -50 dB, in windows of 100 ms (as AudioTools.kt does).
enum SilenceFinder {
  private static let windowMs = 100.0
  private static let soundDb = -50.0

  static func analyze(_ url: URL, durationMs: Double) -> [String: Int]? {
    let asset = AVURLAsset(url: url)
    let headSpan = min(12_000, durationMs / 3)
    let tailSpan = min(20_000, durationMs / 3)
    guard
      let head = measure(asset, fromMs: 0, spanMs: headSpan),
      let tail = measure(asset, fromMs: max(0, durationMs - tailSpan), spanMs: tailSpan)
    else { return nil }
    let start = head.first { $0.db > soundDb }?.timeMs ?? 0
    let end = tail.last { $0.db > soundDb }.map { min(durationMs, $0.timeMs + windowMs) } ?? durationMs
    return ["start": Int(start), "end": Int(end)]
  }

  private static func measure(_ asset: AVURLAsset, fromMs: Double, spanMs: Double) -> [(timeMs: Double, db: Double)]? {
    guard let track = asset.tracks(withMediaType: .audio).first,
      let reader = try? AVAssetReader(asset: asset)
    else { return nil }
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ])
    guard reader.canAdd(output) else { return nil }
    reader.add(output)
    reader.timeRange = CMTimeRange(
      start: CMTime(seconds: fromMs / 1000, preferredTimescale: 48_000),
      duration: CMTime(seconds: spanMs / 1000, preferredTimescale: 48_000))
    guard reader.startReading() else { return nil }

    var windows: [(timeMs: Double, db: Double)] = []
    var bucket = -1.0
    var sum = 0.0
    var count = 0
    func close() {
      if count > 0 {
        let rms = (sum / Double(count)).squareRoot()
        windows.append((bucket, rms <= 1e-9 ? -120 : 20 * log10(rms)))
      }
      sum = 0
      count = 0
    }

    while let buffer = output.copyNextSampleBuffer() {
      guard let block = CMSampleBufferGetDataBuffer(buffer),
        let format = CMSampleBufferGetFormatDescription(buffer),
        let stream = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee
      else { continue }
      let channels = Swift.max(1, Int(stream.mChannelsPerFrame))
      let rate = stream.mSampleRate > 0 ? stream.mSampleRate : 48_000
      let startMs = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(buffer)) * 1000
      let length = CMBlockBufferGetDataLength(block)
      if length < 2 { continue }
      var samples = [Int16](repeating: 0, count: length / 2)
      let copied = samples.withUnsafeMutableBytes {
        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
      }
      if copied != kCMBlockBufferNoErr { continue }
      for frame in 0..<(samples.count / channels) {
        let timeMs = startMs + Double(frame) * 1000 / rate
        let b = (timeMs / windowMs).rounded(.down) * windowMs
        if b != bucket {
          close()
          bucket = b
        }
        var energy = 0.0
        for c in 0..<channels {
          let v = Double(samples[frame * channels + c]) / 32768
          energy += v * v
        }
        sum += energy / Double(channels)
        count += 1
      }
    }
    close()
    return reader.status == .failed || windows.isEmpty ? nil : windows
  }
}
