import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The app version and the phone it runs on, read natively
/// (`MainActivity.kt`, channel `com.flipside/app`).
class AppInfo {
  final String version;
  final String build;
  final String manufacturer;
  final String model;
  final String android;
  final int sdk;

  const AppInfo({
    required this.version,
    required this.build,
    this.manufacturer = '',
    this.model = '',
    this.android = '',
    this.sdk = 0,
  });

  static const unknown = AppInfo(version: '?', build: '?');

  static const _channel = MethodChannel('com.flipside/app');

  static Future<AppInfo> load() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('info') ?? const {};
      return AppInfo(
        version: '${m['version'] ?? '?'}',
        build: '${m['build'] ?? '?'}',
        manufacturer: '${m['manufacturer'] ?? ''}',
        model: '${m['model'] ?? ''}',
        android: '${m['android'] ?? ''}',
        sdk: (m['sdk'] as num?)?.toInt() ?? 0,
      );
    } on PlatformException {
      return unknown;
    } on MissingPluginException {
      return unknown;
    }
  }

  String get versionLabel => build == '?' ? version : '$version ($build)';

  String get phone {
    final name = model.toLowerCase().startsWith(manufacturer.toLowerCase())
        ? model
        : '$manufacturer $model'.trim();
    return name.isEmpty ? 'Unknown phone' : name;
  }

  /// One block for bug reports.
  String describe() => [
        'App: Flipside $versionLabel',
        'Phone: $phone',
        'Android: ${android.isEmpty ? '?' : android}${sdk > 0 ? ' (API $sdk)' : ''}',
      ].join('\n');
}

final appInfoProvider = FutureProvider<AppInfo>((ref) => AppInfo.load());
