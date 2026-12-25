import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../support/platform.dart';

/// What kind of output the music plays on.
enum OutputKind {
  phone('This phone', 'Phone speaker'),
  bluetooth('Bluetooth', 'Bluetooth'),
  wired('Wired headphones', 'Wired'),
  usb('USB audio', 'USB'),
  hdmi('HDMI', 'HDMI'),
  airplay('AirPlay', 'AirPlay'),
  carplay('CarPlay', 'CarPlay'),
  car('Android Auto', 'Android Auto');

  /// Shown when the device has no name of its own.
  final String _fallbackName;

  /// The kind, under the name.
  final String _label;
  String get label => this == phone && onIPhone ? 'iPhone speaker' : _label;

  const OutputKind(this._fallbackName, this._label);

  String get fallbackName => this == phone && onIPhone ? 'This iPhone' : _fallbackName;

  static OutputKind parse(Object? s) =>
      OutputKind.values.firstWhere((k) => k.name == s, orElse: () => OutputKind.phone);
}

class AudioOutputDevice {
  final OutputKind kind;
  final String? _name;

  const AudioOutputDevice(this.kind, [this._name]);

  String get name => _name ?? kind.fallbackName;

  /// Anything but the phone's own speaker.
  bool get external => kind != OutputKind.phone;

  @override
  bool operator ==(Object other) =>
      other is AudioOutputDevice && other.kind == kind && other.name == name;

  @override
  int get hashCode => Object.hash(kind, name);
}

/// Hardware details and Android 14+ bit-perfect mixer state of a connected USB DAC.
class UsbDacInfo {
  final String name;
  final List<int> sampleRates;
  final List<String> encodings;
  final bool bitPerfectSupported;
  final bool bitPerfectActive;
  final int? mixerSampleRate;
  final String? mixerEncoding;

  const UsbDacInfo({
    required this.name,
    this.sampleRates = const [],
    this.encodings = const [],
    this.bitPerfectSupported = false,
    this.bitPerfectActive = false,
    this.mixerSampleRate,
    this.mixerEncoding,
  });

  static UsbDacInfo? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final rates = <int>[
      for (final r in (raw['sampleRates'] as List? ?? const []))
        if (r is num && r > 0) r.toInt(),
    ];
    final encs = <String>[
      for (final e in (raw['encodings'] as List? ?? const []))
        if (e is String && e.isNotEmpty) e,
    ];
    return UsbDacInfo(
      name: (raw['name'] as String?)?.trim().isNotEmpty == true
          ? (raw['name'] as String).trim()
          : 'USB Audio',
      sampleRates: rates,
      encodings: encs,
      bitPerfectSupported: raw['bitPerfectSupported'] == true,
      bitPerfectActive: raw['bitPerfectActive'] == true,
      mixerSampleRate: (raw['mixerSampleRate'] as num?)?.toInt(),
      mixerEncoding: raw['mixerEncoding'] as String?,
    );
  }

  String? get maxRateLabel {
    if (sampleRates.isEmpty) return null;
    return formatSampleRate(sampleRates.last);
  }

  String? get activeFormatLabel {
    final sr = mixerSampleRate;
    final enc = mixerEncoding;
    if (sr == null && enc == null) return null;
    final r = sr != null ? formatSampleRate(sr) : null;
    if (enc != null && r != null) return '$enc · $r';
    return enc ?? r;
  }

  static String formatSampleRate(int hz) =>
      hz % 1000 == 0 ? '${hz ~/ 1000} kHz' : '${(hz / 1000).toStringAsFixed(1)} kHz';
}

/// Dolby Atmos and Android Spatializer capability snapshot for the current
/// audio output device.
class DolbyAudioInfo {
  final bool supported;
  final List<String> decoders;
  final List<String> passthrough;
  final bool oemDolby;
  final bool spatializerAvailable;
  final bool spatializerEnabled;
  final bool canSpatialize;
  final bool headTracking;

  const DolbyAudioInfo({
    this.supported = false,
    this.decoders = const [],
    this.passthrough = const [],
    this.oemDolby = false,
    this.spatializerAvailable = false,
    this.spatializerEnabled = false,
    this.canSpatialize = false,
    this.headTracking = false,
  });

  static const unsupported = DolbyAudioInfo();

  static DolbyAudioInfo fromMap(Object? raw) {
    if (raw is! Map) return unsupported;
    List<String> strList(Object? v) => [
          for (final item in (v as List? ?? const []))
            if (item is String && item.isNotEmpty) item,
        ];
    return DolbyAudioInfo(
      supported: raw['supported'] == true,
      decoders: strList(raw['decoders']),
      passthrough: strList(raw['passthrough']),
      oemDolby: raw['oemDolby'] == true,
      spatializerAvailable: raw['spatializerAvailable'] == true,
      spatializerEnabled: raw['spatializerEnabled'] == true,
      canSpatialize: raw['canSpatialize'] == true,
      headTracking: raw['headTracking'] == true,
    );
  }

  bool get hasAtmosDecoder =>
      decoders.any((d) => d.toLowerCase().contains('atmos') || d.toLowerCase().contains('ac-4'));

  String get summary {
    if (!supported) return 'Not supported on this audio device';
    final parts = <String>[
      if (passthrough.isNotEmpty) 'Passthrough (${passthrough.join(', ')})',
      if (hasAtmosDecoder) 'Dolby Atmos decoder',
      if (oemDolby) 'System Dolby Audio',
      if (canSpatialize)
        spatializerEnabled
            ? (headTracking ? 'Spatial Audio · Head tracking' : 'Spatial Audio on')
            : 'Spatial Audio available',
    ];
    return parts.isEmpty ? 'Dolby Audio supported' : parts.join(' · ');
  }
}

/// The current output and everything connected, as the native side
/// (AudioOutput.kt) reports them.
class AudioOutputState {
  final AudioOutputDevice current;
  final List<AudioOutputDevice> devices;
  final UsbDacInfo? usbDac;
  final int? systemSampleRate;

  /// Android SDK integer (API 34+ adds `MIXER_BEHAVIOR_BIT_PERFECT`).
  final int androidSdk;
  final DolbyAudioInfo dolby;

  const AudioOutputState(
    this.current, [
    this.devices = const [],
    this.usbDac,
    this.systemSampleRate,
    this.androidSdk = 0,
    this.dolby = DolbyAudioInfo.unsupported,
  ]);

  static const phone = AudioOutputState(AudioOutputDevice(OutputKind.phone));

  bool get isUsbActive => current.kind == OutputKind.usb;

  /// Defaults to true when [androidSdk] is 0 so the setting stays enabled
  /// before the first native event arrives.
  bool get supportsUsbBitPerfectApi => androidSdk == 0 || androidSdk >= 34;

  /// Parses one event from `com.flipside/output`. Pure, unit-tested.
  static AudioOutputState fromMap(Object? raw) {
    if (raw is! Map) return phone;
    final current = AudioOutputDevice(OutputKind.parse(raw['kind']), raw['name'] as String?);
    final devices = <AudioOutputDevice>[
      for (final d in (raw['devices'] as List? ?? const []))
        if (d is Map) AudioOutputDevice(OutputKind.parse(d['kind']), d['name'] as String?),
    ];
    return AudioOutputState(
      current,
      devices,
      UsbDacInfo.fromMap(raw['usb']),
      (raw['systemSampleRate'] as num?)?.toInt(),
      (raw['sdk'] as num?)?.toInt() ?? 0,
      DolbyAudioInfo.fromMap(raw['dolby']),
    );
  }

  /// While Android Auto is connected the car decides where music plays.
  AudioOutputState inCar() => AudioOutputState(
        const AudioOutputDevice(OutputKind.car),
        devices,
        usbDac,
        systemSampleRate,
        androidSdk,
        dolby,
      );

  /// Connected outputs other than the current one.
  List<AudioOutputDevice> get others => [
        for (final d in devices)
          if (d != current) d,
      ];
}

/// Whether Android Auto is connected (set by PlayerNotifier from the
/// flipside_car plugin).
final carConnectedProvider = StateProvider<bool>((_) => false);

final _deviceOutputProvider = StreamProvider<AudioOutputState>((ref) {
  return const EventChannel('com.flipside/output')
      .receiveBroadcastStream()
      .map(AudioOutputState.fromMap);
});

/// Where the music is playing right now.
final audioOutputProvider = Provider<AudioOutputState>((ref) {
  final device = ref.watch(_deviceOutputProvider).valueOrNull ?? AudioOutputState.phone;
  return ref.watch(carConnectedProvider) ? device.inCar() : device;
});

class AudioOutputActions {
  AudioOutputActions._();

  static const _channel = MethodChannel('com.flipside/output_actions');

  /// Opens Android's media output picker; Bluetooth settings where the
  /// phone has none.
  static Future<void> chooseOutput() async {
    final shown = await _channel.invokeMethod<bool>('openSwitcher').catchError((_) => false);
    if (shown != true) await openBluetooth();
  }

  static Future<void> openBluetooth() async {
    await _channel.invokeMethod<bool>('openBluetooth').catchError((_) => false);
  }

  static Future<void> openSoundSettings() async {
    await _channel.invokeMethod<bool>('openSoundSettings').catchError((_) => false);
  }

  static Future<UsbDacInfo?> configureUsbDac({
    required bool enabled,
    required bool matchSampleRate,
    int? targetSampleRate,
    int? targetBitDepth,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Object?>('configureUsbDac', {
        'enabled': enabled,
        'matchSampleRate': matchSampleRate,
        'targetSampleRate': targetSampleRate,
        'targetBitDepth': targetBitDepth,
      });
      return UsbDacInfo.fromMap(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<UsbDacInfo?> usbDacStatus() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('usbDacStatus');
      return UsbDacInfo.fromMap(raw);
    } catch (_) {
      return null;
    }
  }
}
