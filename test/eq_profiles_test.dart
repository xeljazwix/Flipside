import 'dart:convert';

import 'package:flipside/core/backup/settings_backup.dart';
import 'package:flipside/core/player/eq_profiles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('parseEqProfiles', () {
    test('reads a Flipside export back', () {
      const p = EqProfile(
        name: 'Night drive',
        bands: [4, 3, 1, 0, -1, 0, 1, 2, 3, 2],
        bass: 0.3,
        width: 0.5,
      );
      final out = parseEqProfiles(exportEqProfiles([p]));
      expect(out, hasLength(1));
      expect(out.first.name, 'Night drive');
      expect(out.first.bands, p.bands);
      expect(out.first.bass, 0.3);
      expect(out.first.width, 0.5);
    });

    test('names an unnamed curve after the file, without AutoEq suffixes', () {
      final out = parseEqProfiles(
        'GraphicEQ: 20 0; 1000 0; 20000 0',
        fileName: 'Sennheiser HD 600 GraphicEQ.txt',
      );
      expect(out.single.name, 'Sennheiser HD 600');
      expect(out.single.bands, everyElement(0));
    });

    test('samples a GraphicEQ curve at the band frequencies', () {
      // +6 dB at the low end falling to 0 at 1 kHz and staying there.
      final out = parseEqProfiles('GraphicEQ: 20 6; 1000 0; 20000 0');
      final b = out.single.bands;
      expect(b[0], greaterThan(4)); // 31 Hz
      expect(b[5], 0); // 1 kHz
      expect(b[9], 0); // 16 kHz
      expect(b[2], lessThan(b[0])); // falls toward 1 kHz
    });

    test('sums Equalizer APO peak filters at each band', () {
      final out = parseEqProfiles('''
Preamp: -6.0 dB
Filter 1: ON PK Fc 1000 Hz Gain 6.0 dB Q 1.41
''');
      final b = out.single.bands;
      expect(b[5], closeTo(6, 0.15)); // 1 kHz: the filter's center
      expect(b[0].abs(), lessThan(0.2)); // 31 Hz: untouched
      expect(b[9].abs(), lessThan(0.2)); // 16 kHz: untouched
    });

    test('reads shelf filters', () {
      final out = parseEqProfiles('Filter 1: ON LSC Fc 105 Hz Gain 5.0 dB Q 0.70');
      final b = out.single.bands;
      expect(b[0], closeTo(5, 0.5)); // well below the corner: full gain
      expect(b[9].abs(), lessThan(0.2));
    });

    test('lifts a curve that sits entirely below 0 dB', () {
      final out = parseEqProfiles('GraphicEQ: 20 -8; 1000 -4; 20000 -4');
      final b = out.single.bands;
      expect(b.reduce((a, c) => a > c ? a : c), 0);
      expect(b[0], lessThan(0));
    });

    test('clamps to the fader range', () {
      final out = parseEqProfiles('20, 0, 0, 0, 0, 0, 0, 0, 0, -30');
      expect(out.single.bands.first, kEqMaxDb);
      expect(out.single.bands.last, -kEqMaxDb);
    });

    test('rejects a settings backup and unknown text', () {
      expect(() => parseEqProfiles('{"type": "flipside-backup", "prefs": {}}'),
          throwsFormatException);
      expect(() => parseEqProfiles('hello there'), throwsFormatException);
      expect(() => parseEqProfiles(''), throwsFormatException);
    });
  });

  group('SettingsBackup', () {
    test('round-trips the settings it owns and leaves the rest out', () async {
      SharedPreferences.setMockInitialValues({
        'appearance.amoled': true,
        'playback.crossfade': 6.0,
        'playback.seekStep': 30,
        'playback.eqProfiles': EqProfile.encodeList(const [
          EqProfile(name: 'Mine', bands: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
        ]),
        'theme_mode': 'dark',
        'search.history': ['lofi', 'jazz'],
        'player.session': '{"queue": []}',
      });
      final text = await SettingsBackup.create(appIcon: 'Night');
      expect(text, isNot(contains('player.session')));

      final b = SettingsBackup.parse(text);
      expect(b.appIcon, 'Night');
      expect(b.eqProfiles, 1);
      expect(b.searches, 2);

      // Restoring over different settings brings the backup's values back
      // and removes settings the backup did not have.
      SharedPreferences.setMockInitialValues({
        'appearance.amoled': false,
        'appearance.tint': 3,
        'player.session': 'kept',
      });
      await SettingsBackup.restore(b);
      final p = await SharedPreferences.getInstance();
      expect(p.getBool('appearance.amoled'), true);
      expect(p.getDouble('playback.crossfade'), 6.0);
      expect(p.getInt('playback.seekStep'), 30);
      expect(p.getString('theme_mode'), 'dark');
      expect(p.getStringList('search.history'), ['lofi', 'jazz']);
      expect(p.containsKey('appearance.tint'), false);
      expect(p.getString('player.session'), 'kept');
    });

    test('ignores keys and values it does not own', () {
      final b = SettingsBackup.parse(jsonEncode({
        'type': kBackupType,
        'version': 1,
        'prefs': {
          'appearance.amoled': {'t': 'bool', 'v': true},
          'appearance.tint': {'t': 'int', 'v': 'three'},
          'auth.cookies': {'t': 'string', 'v': 'secret'},
        },
      }));
      expect(b.prefs.keys, ['appearance.amoled']);
    });

    test('tells an equalizer file and other JSON apart', () {
      expect(() => SettingsBackup.parse(exportEqProfiles(const [])), throwsFormatException);
      expect(() => SettingsBackup.parse('{"a": 1}'), throwsFormatException);
      expect(() => SettingsBackup.parse('not json'), throwsFormatException);
    });
  });
}
