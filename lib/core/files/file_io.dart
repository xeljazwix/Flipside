import 'package:flutter/services.dart';

class PickedText {
  final String? name;
  final String text;
  const PickedText(this.name, this.text);
}

/// Saving and opening small text files through the system file picker
/// (`FileTools.kt`): settings backups and equalizer profiles. No storage
/// permission needed; the user chooses the place.
class FileIO {
  FileIO._();

  static const _channel = MethodChannel('com.flipside/files');

  /// Shows "Save as" with [name] suggested. True when written, false when
  /// writing failed, null when the user cancelled.
  static Future<bool?> saveText(String name, String text, {String mime = 'application/json'}) {
    return _channel.invokeMethod<bool>('saveText', {'name': name, 'mime': mime, 'text': text});
  }

  /// Shows "Open". Null when the user cancelled; throws [PlatformException]
  /// when the file could not be read (or is over 2 MB).
  static Future<PickedText?> openText() async {
    final r = await _channel.invokeMapMethod<String, dynamic>('openText');
    if (r == null) return null;
    return PickedText(r['name'] as String?, (r['text'] as String?) ?? '');
  }
}
