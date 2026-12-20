import 'dart:typed_data';

import 'package:flipside/core/api/audio_addon.dart';
import 'package:flipside/core/api/flac_header.dart';
import 'package:flipside/core/api/stream_service.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _makeFlacHeader({
  required int sampleRate,
  required int channels,
  required int bitDepth,
  required int totalSamples,
}) {
  final out = Uint8List(42);
  out[0] = 0x66;
  out[1] = 0x4C;
  out[2] = 0x61;
  out[3] = 0x43;
  // Metadata block header: type 0 (STREAMINFO), length 34 bytes.
  out[4] = 0x00;
  out[5] = 0x00;
  out[6] = 0x00;
  out[7] = 0x22;
  final ch = (channels - 1) & 0x07;
  final bd = (bitDepth - 1) & 0x1F;
  final hiSamples = (totalSamples ~/ 0x100000000) & 0x0F;
  final loSamples = totalSamples & 0xFFFFFFFF;

  out[18] = (sampleRate >> 12) & 0xFF;
  out[19] = (sampleRate >> 4) & 0xFF;
  out[20] = ((sampleRate & 0x0F) << 4) | (ch << 1) | ((bd >> 4) & 0x01);
  out[21] = ((bd & 0x0F) << 4) | hiSamples;
  out[22] = (loSamples >> 24) & 0xFF;
  out[23] = (loSamples >> 16) & 0xFF;
  out[24] = (loSamples >> 8) & 0xFF;
  out[25] = loSamples & 0xFF;
  return out;
}

void main() {
  group('FlacHeader', () {
    test('parses 16-bit 44.1 kHz stereo STREAMINFO', () {
      final bytes = _makeFlacHeader(
        sampleRate: 44100,
        channels: 2,
        bitDepth: 16,
        totalSamples: 8820000, // 200 seconds
      );
      final h = FlacHeader.parse(bytes);
      expect(h, isNotNull);
      expect(h!.sampleRate, 44100);
      expect(h.channels, 2);
      expect(h.bitDepth, 16);
      expect(h.totalSamples, 8820000);
      expect(h.duration, const Duration(seconds: 200));
      expect(h.pcmBitrate, 1411200);
    });

    test('parses 24-bit 96 kHz stereo STREAMINFO', () {
      final bytes = _makeFlacHeader(
        sampleRate: 96000,
        channels: 2,
        bitDepth: 24,
        totalSamples: 23040000, // 240 seconds
      );
      final h = FlacHeader.parse(bytes);
      expect(h, isNotNull);
      expect(h!.sampleRate, 96000);
      expect(h.channels, 2);
      expect(h.bitDepth, 24);
      expect(h.duration, const Duration(seconds: 240));
    });

    test('rejects non-FLAC and truncated headers', () {
      expect(FlacHeader.parse(const [0x49, 0x44, 0x33]), isNull);
      final bad = _makeFlacHeader(
        sampleRate: 44100,
        channels: 2,
        bitDepth: 16,
        totalSamples: 44100,
      );
      bad[0] = 0x00;
      expect(FlacHeader.parse(bad), isNull);
    });
  });

  group('AudioAddonParser', () {
    test('normalizes manifest and base URLs', () {
      final a = AudioAddonParser.normalizeUrls('https://example.org/qobuz/manifest.json');
      expect(a?.manifestUrl, 'https://example.org/qobuz/manifest.json');
      expect(a?.baseUrl, 'https://example.org/qobuz');

      final b = AudioAddonParser.normalizeUrls('https://example.org/k/abc123/');
      expect(b?.manifestUrl, 'https://example.org/k/abc123/manifest.json');
      expect(b?.baseUrl, 'https://example.org/k/abc123');

      final c = AudioAddonParser.normalizeUrls('http://100.64.0.2:8000');
      expect(c?.manifestUrl, 'http://100.64.0.2:8000/manifest.json');
      expect(c?.baseUrl, 'http://100.64.0.2:8000');

      expect(AudioAddonParser.normalizeUrls(''), isNull);
      expect(AudioAddonParser.normalizeUrls('ftp://example.org/manifest.json'), isNull);
    });

    test('parses manifest with quality options and defaults', () {
      final addon = AudioAddonParser.parseManifest(
        {
          'id': 'org.example.lossless',
          'name': 'Example Lossless',
          'description': 'Self-hosted FLAC source',
          'version': '1.2.0',
          'resources': ['search', 'stream'],
          'allowDownloads': 1,
          'settings': [
            {
              'key': 'quality',
              'default': 'hires',
              'options': [
                {'label': 'Hi-Res 24-bit FLAC', 'value': 'hires'},
                {'label': 'CD 16-bit FLAC', 'value': 'lossless'},
                {'label': 'MP3 320', 'value': 'high'},
              ],
            },
            {'key': 'prefer', 'default': 'studio'},
          ],
        },
        manifestUrl: 'https://example.org/manifest.json',
        baseUrl: 'https://example.org',
      );
      expect(addon.id, 'org.example.lossless');
      expect(addon.name, 'Example Lossless');
      expect(addon.selectedQuality, 'hires');
      expect(addon.selectedQualityLabel, 'Hi-Res 24-bit FLAC');
      expect(addon.qualityOptions.length, 3);
      expect(addon.queryParams, {'prefer': 'studio', 'quality': 'hires'});
      expect(addon.allowDownloads, isTrue);

      final decoded = AudioAddon.decodeList(AudioAddon.encodeList([addon]));
      expect(decoded.length, 1);
      expect(decoded.first.id, addon.id);
      expect(decoded.first.selectedQuality, 'hires');
      expect(decoded.first.qualityOptions.length, 3);
    });

    test('rejects manifest missing search or stream resource', () {
      expect(
        () => AudioAddonParser.parseManifest(
          {
            'id': 'org.bad',
            'name': 'Bad',
            'resources': ['search'],
          },
          manifestUrl: 'https://example.org/manifest.json',
          baseUrl: 'https://example.org',
        ),
        throwsFormatException,
      );
    });

    test('parses search candidates and picks exact studio match over remix/cover', () {
      final candidates = AudioAddonParser.parseSearchResults({
        'tracks': [
          {
            'id': '1',
            'title': 'Blinding Lights (Karaoke Version)',
            'artist': 'The Weeknd',
            'duration': 200,
          },
          {
            'id': '2',
            'title': 'Blinding Lights (Live)',
            'artists': ['The Weeknd'],
            'duration': 253,
          },
          {
            'id': '3',
            'title': 'Blinding Lights',
            'artistNames': ['The Weeknd'],
            'duration': 200040, // milliseconds
            'format': 'flac',
          },
        ],
      });
      expect(candidates.length, 3);
      expect(candidates[2].duration, const Duration(milliseconds: 200040));

      final match = AudioAddonParser.pickBest(
        candidates,
        wantedTitle: 'Blinding Lights',
        wantedArtists: const ['The Weeknd'],
        wantedDuration: const Duration(seconds: 200),
      );
      expect(match?.id, '3');
    });

    test('parses stream JSON payload and rejects encrypted streams', () {
      final payload = AudioAddonParser.parseStreamResponse({
        'url': 'https://cdn.example.org/track.flac',
        'mimeType': 'audio/flac',
        'bitDepth': 24,
        'sampleRate': 96000,
        'bitrate': 2850, // kbps auto-converted to bps
        'headers': {'Referer': 'https://example.org/'},
      });
      expect(payload, isNotNull);
      expect(payload!.url, 'https://cdn.example.org/track.flac');
      expect(payload.bitDepth, 24);
      expect(payload.sampleRate, 96000);
      expect(payload.bitrate, 2850000);
      expect(payload.headers['Referer'], 'https://example.org/');

      expect(
        AudioAddonParser.parseStreamResponse({
          'url': 'https://cdn.example.org/drm.flac',
          'encrypted': true,
        }),
        isNull,
      );
    });

    test('normalizes and reorders audio source priority list', () {
      const a1 = AudioAddon(
        id: 'qobuz',
        name: 'Qobuz',
        manifestUrl: 'https://a.example/manifest.json',
        baseUrl: 'https://a.example',
      );
      const a2 = AudioAddon(
        id: 'archive',
        name: 'Archive',
        manifestUrl: 'https://b.example/manifest.json',
        baseUrl: 'https://b.example',
      );

      final normalized = AudioAddonParser.normalizeOrder(
        const ['jiosaavn', 'addon:removed', 'youtube'],
        const [a1, a2],
      );
      expect(normalized, ['addon:qobuz', 'addon:archive', 'jiosaavn', 'youtube']);

      final reordered = AudioAddonParser.reorder(normalized, 2, 0);
      expect(reordered, ['jiosaavn', 'addon:qobuz', 'addon:archive', 'youtube']);

      final movedDown = AudioAddonParser.reorder(normalized, 0, 2);
      expect(movedDown, ['addon:archive', 'jiosaavn', 'addon:qobuz', 'youtube']);
    });
  });

  group('StreamResult lossless metadata', () {
    test('formats lossless and hi-res labels cleanly', () {
      const cd = StreamResult(
        url: 'https://cdn.example/1.flac',
        mimeType: 'audio/flac',
        bitrate: 920000,
        itag: 0,
        source: 'addon:qobuz',
        sourceName: 'My Qobuz',
        bitDepth: 16,
        sampleRate: 44100,
      );
      expect(cd.isLossless, isTrue);
      expect(cd.isHiRes, isFalse);
      expect(cd.isHighBitrate, isTrue);
      expect(cd.resolutionLabel, '16-bit / 44.1 kHz');
      expect(cd.qualityLabel, '16-bit / 44.1 kHz FLAC');
      expect(cd.sourceLabel, 'My Qobuz');

      const hiRes = StreamResult(
        url: 'https://cdn.example/2.flac',
        mimeType: 'audio/flac',
        bitrate: 2900000,
        itag: 0,
        bitDepth: 24,
        sampleRate: 96000,
      );
      expect(hiRes.isLossless, isTrue);
      expect(hiRes.isHiRes, isTrue);
      expect(hiRes.resolutionLabel, '24-bit / 96 kHz');

      const atmos = StreamResult(
        url: 'https://cdn.example/3.m4a',
        mimeType: 'audio/eac3-joc',
        bitrate: 768000,
        itag: 0,
      );
      expect(atmos.isDolby, isTrue);
      expect(atmos.isDolbyAtmos, isTrue);
      expect(atmos.isHighBitrate, isTrue);
      expect(atmos.codecLabel, 'ATMOS');
      expect(atmos.qualityLabel, 'Dolby Atmos');
    });
  });

  group('StreamService priority fallback & visitorData', () {
    const qobuz = AudioAddon(
      id: 'qobuz',
      name: 'Qobuz',
      manifestUrl: 'https://q.example/manifest.json',
      baseUrl: 'https://q.example',
    );
    const disabledAddon = AudioAddon(
      id: 'off',
      name: 'Disabled',
      manifestUrl: 'https://off.example/manifest.json',
      baseUrl: 'https://off.example',
      enabled: false,
    );
    const streamOnly = AudioAddon(
      id: 'stream_only',
      name: 'Stream Only',
      manifestUrl: 'https://s.example/manifest.json',
      baseUrl: 'https://s.example',
      allowDownloads: false,
    );

    test('walks exact priority order on lossless and skips disabled sources', () {
      final plan = StreamService.buildSourcePlan(
        quality: AudioQuality.lossless,
        sourceOrder: const ['addon:qobuz', 'addon:off', 'jiosaavn', 'youtube'],
        audioAddons: const [qobuz, disabledAddon],
        jiosaavnEnabled: true,
      );
      expect(plan, ['addon:qobuz', 'jiosaavn', 'youtube']);

      final ytFirst = StreamService.buildSourcePlan(
        quality: AudioQuality.lossless,
        sourceOrder: const ['youtube', 'addon:qobuz', 'jiosaavn'],
        audioAddons: const [qobuz],
        jiosaavnEnabled: true,
      );
      expect(ytFirst, ['youtube', 'addon:qobuz', 'jiosaavn']);
    });

    test('falls back through remaining enabled sources in priority order on standard qualities', () {
      final bestPlan = StreamService.buildSourcePlan(
        quality: AudioQuality.best,
        sourceOrder: const ['addon:qobuz', 'jiosaavn', 'youtube'],
        audioAddons: const [qobuz],
        jiosaavnEnabled: true,
      );
      // Preferred tier (YouTube) first, then remaining enabled sources in exact priority order.
      expect(bestPlan, ['youtube', 'addon:qobuz', 'jiosaavn']);

      final afterYtFails = StreamService.buildSourcePlan(
        quality: AudioQuality.best,
        sourceOrder: const ['addon:qobuz', 'jiosaavn', 'youtube'],
        audioAddons: const [qobuz],
        jiosaavnEnabled: true,
        skipSources: const {'youtube'},
      );
      expect(afterYtFails, ['addon:qobuz', 'jiosaavn']);

      final afterFirstTwoFail = StreamService.buildSourcePlan(
        quality: AudioQuality.best,
        sourceOrder: const ['addon:qobuz', 'jiosaavn', 'youtube'],
        audioAddons: const [qobuz],
        jiosaavnEnabled: true,
        skipSources: const {'youtube', 'addon:qobuz'},
      );
      expect(afterFirstTwoFail, ['jiosaavn']);

      final exhausted = StreamService.buildSourcePlan(
        quality: AudioQuality.best,
        sourceOrder: const ['addon:qobuz', 'jiosaavn', 'youtube'],
        audioAddons: const [qobuz],
        jiosaavnEnabled: true,
        skipSources: const {'youtube', 'addon:qobuz', 'jiosaavn'},
      );
      expect(exhausted, isEmpty);
    });

    test('respects max quality tier and download permissions', () {
      final maxPlan = StreamService.buildSourcePlan(
        quality: AudioQuality.max,
        sourceOrder: const ['addon:qobuz', 'jiosaavn', 'youtube'],
        audioAddons: const [qobuz],
        jiosaavnEnabled: true,
      );
      expect(maxPlan, ['jiosaavn', 'youtube', 'addon:qobuz']);

      final dlPlan = StreamService.buildSourcePlan(
        quality: AudioQuality.lossless,
        sourceOrder: const ['addon:stream_only', 'addon:qobuz', 'youtube'],
        audioAddons: const [streamOnly, qobuz],
        jiosaavnEnabled: false,
        forDownload: true,
      );
      expect(dlPlan, ['addon:qobuz', 'youtube']);
    });

    test('extracts visitorData token from sw.js_data response', () {
      const sample = ")]}'\n[[\"other\",[\"CgtSTURUYzNxcTVnVSi0oJzZBjIKCgJMWRIEGgAgNQ%3D%3D\"]]]";
      expect(
        StreamService.extractVisitorDataFromSwJs(sample),
        'CgtSTURUYzNxcTVnVSi0oJzZBjIKCgJMWRIEGgAgNQ%3D%3D',
      );
      expect(StreamService.extractVisitorDataFromSwJs('not json'), isNull);
    });
  });
}
