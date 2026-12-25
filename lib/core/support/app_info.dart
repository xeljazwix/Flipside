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

  /// The iOS version; empty on Android.
  final String ios;

  const AppInfo({
    required this.version,
    required this.build,
    this.manufacturer = '',
    this.model = '',
    this.android = '',
    this.sdk = 0,
    this.ios = '',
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
        ios: '${m['ios'] ?? ''}',
      );
    } on PlatformException {
      return unknown;
    } on MissingPluginException {
      return unknown;
    }
  }

  /// Opens Flipside's page in the system settings (iOS).
  static Future<bool> openSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openSettings') ?? false;
    } catch (_) {
      return false;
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
        if (ios.isNotEmpty)
          'iOS: $ios'
        else
          'Android: ${android.isEmpty ? '?' : android}${sdk > 0 ? ' (API $sdk)' : ''}',
      ].join('\n');
}

final appInfoProvider = FutureProvider<AppInfo>((ref) => AppInfo.load());
