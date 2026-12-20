import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ScreenShape {
  ScreenShape._();

  static const _channel = MethodChannel('com.flipside/display');

  /// 0 until [load] has run or when the phone does not report it.
  static double cornerRadius = 0;

  static bool? _highRefresh;

  /// Asks Android for the display's fastest refresh rate ([on]) or gives the
  /// choice back to the system. Repeated calls with the same value do nothing.
  static void setHighRefresh(bool on) {
    if (_highRefresh == on) return;
    _highRefresh = on;
    _channel.invokeMethod<void>('highRefresh', on).catchError((Object e) {
      debugPrint('[ScreenShape] refresh rate not set: $e');
    });
  }

  static Future<void> load() async {
    try {
      final r = await _channel.invokeMethod<double>('cornerRadius');
      if (r != null && r > 0) cornerRadius = r;
    } catch (e) {
      debugPrint('[ScreenShape] corner radius unavailable: $e');
    }
  }
}
