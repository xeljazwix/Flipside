import 'package:flipside/core/player/audio_output.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses the current output and the connected ones', () {
    final s = AudioOutputState.fromMap({
      'kind': 'bluetooth',
      'name': 'Galaxy Buds2 Pro',
      'devices': [
        {'kind': 'bluetooth', 'name': 'Galaxy Buds2 Pro'},
        {'kind': 'phone', 'name': null},
      ],
    });
    expect(s.current.kind, OutputKind.bluetooth);
    expect(s.current.name, 'Galaxy Buds2 Pro');
    expect(s.current.external, isTrue);
    expect(s.others.single.kind, OutputKind.phone);
    expect(s.others.single.name, 'This phone');
  });

  test('nameless devices and bad input fall back to plain words', () {
    expect(AudioOutputState.fromMap({'kind': 'wired'}).current.name, 'Wired headphones');
    expect(AudioOutputState.fromMap({'kind': 'something-new'}).current.kind, OutputKind.phone);
    expect(AudioOutputState.fromMap(null).current.kind, OutputKind.phone);
    expect(AudioOutputState.fromMap(null).current.external, isFalse);
  });

  test('Android Auto takes over the current output while connected', () {
    final s = AudioOutputState.fromMap({
      'kind': 'bluetooth',
      'name': 'Car',
      'devices': [
        {'kind': 'bluetooth', 'name': 'Car'},
      ],
    }).inCar();
    expect(s.current.kind, OutputKind.car);
    expect(s.current.name, 'Android Auto');
    expect(s.others.single.name, 'Car');
  });

  test('parses USB DAC capabilities and bit-perfect status', () {
    final s = AudioOutputState.fromMap({
      'kind': 'usb',
      'name': 'FiiO KA11',
      'sdk': 35,
      'systemSampleRate': 48000,
      'devices': [
        {'kind': 'usb', 'name': 'FiiO KA11'},
        {'kind': 'phone', 'name': null},
      ],
      'usb': {
        'name': 'FiiO KA11',
        'sampleRates': [44100, 48000, 96000, 192000],
        'encodings': ['16-bit PCM', '24-bit PCM', '32-bit PCM'],
        'bitPerfectSupported': true,
        'bitPerfectActive': true,
        'mixerSampleRate': 96000,
        'mixerEncoding': '24-bit PCM',
      },
    });
    expect(s.isUsbActive, isTrue);
    expect(s.supportsUsbBitPerfectApi, isTrue);
    expect(s.systemSampleRate, 48000);
    expect(s.usbDac, isNotNull);
    expect(s.usbDac!.maxRateLabel, '192 kHz');
    expect(s.usbDac!.bitPerfectActive, isTrue);
    expect(s.usbDac!.activeFormatLabel, '24-bit PCM · 96 kHz');
  });

  test('parses Dolby Atmos and Spatializer device capabilities', () {
    final supported = AudioOutputState.fromMap({
      'kind': 'bluetooth',
      'name': 'Galaxy Buds3 Pro',
      'sdk': 35,
      'dolby': {
        'supported': true,
        'decoders': ['Dolby Atmos (DD+ JOC)', 'Dolby Digital+'],
        'passthrough': <String>[],
        'oemDolby': true,
        'spatializerAvailable': true,
        'spatializerEnabled': true,
        'canSpatialize': true,
        'headTracking': true,
      },
    });
    expect(supported.dolby.supported, isTrue);
    expect(supported.dolby.hasAtmosDecoder, isTrue);
    expect(supported.dolby.headTracking, isTrue);
    expect(supported.dolby.summary, contains('Dolby Atmos decoder'));
    expect(supported.dolby.summary, contains('Head tracking'));

    final unsupported = AudioOutputState.fromMap({
      'kind': 'phone',
      'dolby': {'supported': false},
    });
    expect(unsupported.dolby.supported, isFalse);
    expect(unsupported.dolby.summary, 'Not supported on this audio device');
  });
}
