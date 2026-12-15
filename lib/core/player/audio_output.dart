import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What kind of output the music plays on.
enum OutputKind {
  phone('This phone', 'Phone speaker'),
  bluetooth('Bluetooth', 'Bluetooth'),
  wired('Wired headphones', 'Wired'),
  usb('USB audio', 'USB'),
  hdmi('HDMI', 'HDMI'),
  car('Android Auto', 'Android Auto');

  /// Shown when the device has no name of its own.
  final String fallbackName;

  /// The kind, under the name.
  final String label;

  const OutputKind(this.fallbackName, this.label);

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

/// The current output and everything connected, as the native side
/// (AudioOutput.kt) reports them.
class AudioOutputState {
  final AudioOutputDevice current;
  final List<AudioOutputDevice> devices;

  const AudioOutputState(this.current, [this.devices = const []]);

  static const phone = AudioOutputState(AudioOutputDevice(OutputKind.phone));

  /// Parses one event from `com.flipside/output`. Pure, unit-tested.
  static AudioOutputState fromMap(Object? raw) {
    if (raw is! Map) return phone;
    final current = AudioOutputDevice(OutputKind.parse(raw['kind']), raw['name'] as String?);
    final devices = <AudioOutputDevice>[
      for (final d in (raw['devices'] as List? ?? const []))
        if (d is Map) AudioOutputDevice(OutputKind.parse(d['kind']), d['name'] as String?),
    ];
    return AudioOutputState(current, devices);
  }

  /// While Android Auto is connected the car decides where music plays.
  AudioOutputState inCar() => AudioOutputState(const AudioOutputDevice(OutputKind.car), devices);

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
}
