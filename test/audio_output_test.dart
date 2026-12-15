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
}
