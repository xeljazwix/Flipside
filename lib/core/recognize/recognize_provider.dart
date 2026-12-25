import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

import '../api/spotify_matcher.dart';
import '../models/music_models.dart';
import '../player/player_provider.dart';
import '../support/platform.dart';
import 'mic_spectrum.dart';
import 'recognize_history.dart';
import 'shazam_client.dart';
import 'shazam_signature.dart';

/// Shown when the microphone was refused; the page offers the way to Settings.
final kMicDenied = 'Flipside needs the microphone to recognize songs. Allow it in '
    '${onIPhone ? 'Settings' : 'Android settings'}.';

enum RecognizePhase { idle, listening, found, notFound, failed }

class RecognizeState {
  final RecognizePhase phase;
  final ShazamMatch? match;

  final FlipTrack? track;
  final bool lookingUp;
  final String? message;

  const RecognizeState({
    this.phase = RecognizePhase.idle,
    this.match,
    this.track,
    this.lookingUp = false,
    this.message,
  });

  bool get listening => phase == RecognizePhase.listening;
}

/// Tries a match after about 4, 7 and 11 seconds (each try fingerprints
/// everything heard so far), stopping at the first match.
class RecognizeNotifier extends StateNotifier<RecognizeState> {
  RecognizeNotifier(this._ref) : super(const RecognizeState());

  final Ref _ref;

  final level = ValueNotifier<double>(0);

  final spectrum = ValueNotifier<Float64List>(Float64List(48));

  final _analyzer = MicSpectrum(count: 48);
  final _tail = Int16List(MicSpectrum.size);

  static const _tries = [4, 7, 11];
  static const _rate = ShazamSignature.sampleRate;

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _sub;
  final _audio = BytesBuilder(copy: false);
  int _bytes = 0;
  int _nextTry = 0;
  bool _trying = false;
  int _run = 0;

  Future<void> start() async {
    if (state.listening) return;
    final run = ++_run;
    await _stopRecorder();
    _audio.clear();
    _bytes = 0;
    _nextTry = 0;
    _trying = false;
    level.value = 0;
    state = const RecognizeState(phase: RecognizePhase.listening);
    final rec = AudioRecorder();
    _recorder = rec;
    try {
      if (!await rec.hasPermission()) {
        if (run != _run) return;
        _fail(kMicDenied);
        return;
      }
      final stream = await rec.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: _rate,
        numChannels: 1,
        autoGain: false,
        echoCancel: false,
        noiseSuppress: false,
      ));
      if (run != _run || !mounted) return;
      _sub = stream.listen((chunk) => _onChunk(chunk, run), onError: (Object _) {
        if (run == _run) _fail("The microphone stopped. Try again.");
      });
    } catch (_) {
      if (run == _run) _fail("Couldn't start the microphone. Try again.");
    }
  }

  void _onChunk(Uint8List chunk, int run) {
    if (run != _run || !state.listening) return;
    _audio.add(chunk);
    _bytes += chunk.length;
    _updateLevel(chunk);
    _updateSpectrum(chunk);
    final seconds = _bytes / 2 / _rate;
    if (!_trying && _nextTry < _tries.length && seconds >= _tries[_nextTry]) {
      _nextTry++;
      unawaited(_try(run, last: _nextTry == _tries.length));
    }
  }

  void _updateLevel(Uint8List chunk) {
    final data = ByteData.sublistView(chunk);
    final n = chunk.length ~/ 2;
    if (n == 0) return;
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      final s = data.getInt16(i * 2, Endian.little) / 32768.0;
      sum += s * s;
    }
    final rms = math.sqrt(sum / n);
    final db = rms > 0 ? 20 * math.log(rms) / math.ln10 : -90.0;
    final target = ((db + 55) / 45).clamp(0.0, 1.0);
    final v = level.value;
    level.value = target > v ? v + (target - v) * 0.6 : v + (target - v) * 0.15;
  }

  void _updateSpectrum(Uint8List chunk) {
    final n = chunk.length ~/ 2;
    if (n == 0) return;
    final data = ByteData.sublistView(chunk);
    if (n >= _tail.length) {
      for (var i = 0; i < _tail.length; i++) {
        _tail[i] = data.getInt16((n - _tail.length + i) * 2, Endian.little);
      }
    } else {
      _tail.setRange(0, _tail.length - n, _tail, n);
      for (var i = 0; i < n; i++) {
        _tail[_tail.length - n + i] = data.getInt16(i * 2, Endian.little);
      }
    }
    final fresh = _analyzer.bands(_tail);
    final old = spectrum.value;
    final next = Float64List(fresh.length);
    for (var i = 0; i < next.length; i++) {
      final o = i < old.length ? old[i] : 0.0;
      next[i] = fresh[i] > o ? fresh[i] : o + (fresh[i] - o) * 0.25;
    }
    spectrum.value = next;
  }

  Future<void> _try(int run, {required bool last}) async {
    _trying = true;
    final all = _audio.toBytes();
    // At most the last 12 seconds, a whole number of samples.
    final keep = math.min(all.length ~/ 2, 12 * _rate);
    final start = all.length - keep * 2;
    final samples = Int16List.view(Uint8List.fromList(all.sublist(start, start + keep * 2)).buffer);
    try {
      final uri = await Isolate.run(() => ShazamSignature.dataUri(samples));
      final match = await ShazamClient.recognize(samples, dataUri: uri);
      if (run != _run || !mounted) return;
      if (match != null) {
        await _stopRecorder();
        state = RecognizeState(phase: RecognizePhase.found, match: match, lookingUp: true);
        _ref.read(recognizeHistoryProvider.notifier).add(match);
        unawaited(_lookUp(match, run));
        return;
      }
      if (last) {
        await _stopRecorder();
        state = const RecognizeState(
          phase: RecognizePhase.notFound,
          message: 'No match. Get closer to the music and try again.',
        );
      }
    } on ShazamException catch (e) {
      if (run == _run) _fail(e.message);
    } catch (_) {
      if (run == _run) _fail('Something went wrong. Try again.');
    } finally {
      if (run == _run) _trying = false;
      // A try that ended after the next was due starts it now.
      if (run == _run && state.listening && _nextTry < _tries.length && _bytes / 2 / _rate >= _tries[_nextTry]) {
        _nextTry++;
        unawaited(_try(run, last: _nextTry == _tries.length));
      }
    }
  }

  Future<void> _lookUp(ShazamMatch m, int run) async {
    final found = await lookUp(m);
    _ref.read(recognizeHistoryProvider.notifier).setTrack(m, found);
    if (run != _run || !mounted) return;
    state = RecognizeState(phase: RecognizePhase.found, match: m, track: found);
  }

  static Future<FlipTrack?> lookUp(ShazamMatch m) async {
    final query = FlipTrack(
      id: 'shazam:${m.key}',
      title: m.title,
      artistName: m.artist,
      artists: [FlipArtistRef(name: m.artist)],
      albumName: m.album,
      thumbnailUrl: m.coverUrl,
      isrc: m.isrc,
      source: FlipSource.spotify,
    );
    try {
      return await SpotifyMatcher.instance.resolve(query);
    } catch (_) {
      return null;
    }
  }

  void _fail(String message) {
    unawaited(_stopRecorder());
    if (mounted) state = RecognizeState(phase: RecognizePhase.failed, message: message);
  }

  Future<void> cancel() async {
    _run++;
    await _stopRecorder();
    if (mounted) state = const RecognizeState();
  }

  Future<void> _stopRecorder() async {
    level.value = 0;
    _tail.fillRange(0, _tail.length, 0);
    spectrum.value = Float64List(_analyzer.count);
    await _sub?.cancel();
    _sub = null;
    final r = _recorder;
    _recorder = null;
    if (r != null) {
      try {
        await r.stop();
      } catch (_) {}
      await r.dispose();
      if (onIPhone) {
        // Recording leaves the app in play-and-record, where music comes out
        // quietly and in phone quality.
        try {
          final session = await AudioSession.instance;
          await session.configure(const AudioSessionConfiguration.music());
          // It also asked for 16 kHz, which would dull everything after it.
          if (mounted) _ref.read(playerProvider.notifier).syncSampleRate();
        } catch (_) {}
      }
    }
  }

  @override
  void dispose() {
    _run++;
    unawaited(_stopRecorder());
    level.dispose();
    spectrum.dispose();
    super.dispose();
  }
}

final recognizeProvider =
    StateNotifierProvider<RecognizeNotifier, RecognizeState>((ref) => RecognizeNotifier(ref));
