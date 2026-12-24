import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum SaveImageResult { saved, denied, failed }

/// Sends a finished picture (a share card) out of the app: to Photos, the
/// clipboard or the share sheet (ImageTools in packages/flipside_ios).
class ImageExport {
  ImageExport._();

  static const _channel = MethodChannel('com.flipside/images');

  static Future<SaveImageResult> save(Uint8List png) async {
    try {
      final r = await _channel.invokeMethod<String>('save', {'png': png});
      return switch (r) {
        'saved' => SaveImageResult.saved,
        'denied' => SaveImageResult.denied,
        _ => SaveImageResult.failed,
      };
    } catch (e) {
      debugPrint('[ImageExport] save failed: $e');
      return SaveImageResult.failed;
    }
  }

  static Future<bool> copy(Uint8List png) => _call('copy', {'png': png});

  /// False also when the share sheet was closed without sharing.
  static Future<bool> share(Uint8List png, String name) =>
      _call('share', {'png': png, 'name': name});

  static Future<bool> _call(String method, Map<String, Object?> args) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } catch (e) {
      debugPrint('[ImageExport] $method failed: $e');
      return false;
    }
  }
}
