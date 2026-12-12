import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A small log kept on the phone so bug reports can carry what happened.
///
/// Everything that goes through `debugPrint`, plus uncaught Flutter and
/// platform errors, lands in a ring of recent lines and in
/// `<app support>/logs/app.log`. The previous run's file is kept as
/// `app.prev.log`, so a crash is still there after the app restarts. Lines
/// are scrubbed of tokens, cookies, keys and email addresses before they are
/// stored. Nothing leaves the phone unless the user sends a report.
class AppLog {
  static const _ringSize = 600;
  static const _fileLimit = 512 * 1024;

  static final _ring = ListQueue<String>();
  static IOSink? _sink;
  static int _written = 0;
  static String _previous = '';

  static Future<void> start() async {
    final previousPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      previousPrint(message, wrapWidth: wrapWidth);
      if (message != null) add(message);
    };

    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (details) {
      add('ERROR ${details.exceptionAsString()}\n${details.stack ?? ''}');
      previousFlutterError?.call(details);
    };
    final previousPlatformError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      add('ERROR $error\n$stack');
      return previousPlatformError?.call(error, stack) ?? false;
    };

    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/logs');
      await dir.create(recursive: true);
      final current = File('${dir.path}/app.log');
      final prev = File('${dir.path}/app.prev.log');
      if (await current.exists()) {
        if (await prev.exists()) await prev.delete();
        await current.rename(prev.path);
      }
      if (await prev.exists()) _previous = lastLines(await prev.readAsString(), 200);
      _sink = current.openWrite();
    } catch (_) {
      // Without a file the in-memory ring still works.
    }
    add('Flipside started');
  }

  static void add(String message) {
    final line = '${_time(DateTime.now())} ${scrub(message)}';
    _ring.addLast(line);
    while (_ring.length > _ringSize) {
      _ring.removeFirst();
    }
    if (_sink != null && _written < _fileLimit) {
      _sink!.writeln(line);
      _written += line.length + 1;
    }
  }

  /// This run's log, oldest line first.
  static String get current => _ring.join('\n');

  /// The end of the previous run's log (empty on a first run).
  static String get previous => _previous;

  /// Both runs, the previous one first, for a full report.
  static String get full => [
        if (_previous.isNotEmpty) '--- previous run ---\n$_previous',
        '--- this run ---\n$current',
      ].join('\n');

  static String _time(DateTime t) =>
      '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}.${t.millisecond.toString().padLeft(3, '0')}';

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String lastLines(String text, int count) {
    final lines = text.trimRight().split('\n');
    return lines.length <= count ? lines.join('\n') : lines.sublist(lines.length - count).join('\n');
  }

  static final _rules = <(RegExp, String Function(Match))>[
    // Stream URLs carry the phone's IP address and signed parameters.
    (RegExp(r'https?://[^\s"]*googlevideo\.com[^\s"]*'), (_) => '[stream url]'),
    (RegExp(r'Bearer\s+[A-Za-z0-9._~+/=-]+'), (_) => 'Bearer [hidden]'),
    (
      RegExp(r'\b(sp_dc|sp_key|SAPISID|APISID|HSID|SSID|SID|SIDCC|LOGIN_INFO|__Secure-[\w-]+)=[^;\s"]+'),
      (m) => '${m[1]}=[hidden]'
    ),
    (
      RegExp(r'''\b(api[_-]?key|key|token|access_?token|refresh_?token|authorization|cookie|password|secret)(["']?\s*[:=]\s*["']?)[^"'&\s,;}]+''',
          caseSensitive: false),
      (m) => '${m[1]}${m[2]}[hidden]'
    ),
    // Provider key shapes (OpenAI, Claude, OpenRouter, Google, Groq, Firecrawl).
    (RegExp(r'\b(sk-[A-Za-z0-9_-]{10,}|AIza[0-9A-Za-z_-]{20,}|gsk_[A-Za-z0-9]{10,}|fc-[A-Za-z0-9]{16,})'),
        (_) => '[key]'),
    (RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+'), (_) => '[email]'),
  ];

  /// Removes sign-in data, keys and email addresses from a log line.
  static String scrub(String text) {
    var out = text;
    for (final (pattern, replace) in _rules) {
      out = out.replaceAllMapped(pattern, replace);
    }
    return out;
  }
}
