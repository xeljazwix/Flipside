import 'package:flutter/services.dart';

/// Whether Android Auto is showing Flipside right now. The native side
/// (FlipsideCarPlugin) follows androidx.car.app's CarConnection and calls
/// back on every change.
class FlipsideCar {
  FlipsideCar._();

  static const _channel = MethodChannel('com.flipside/car');

  /// Calls [onChange] with true while connected to Android Auto (or
  /// Android Automotive), false otherwise. Also called once at start.
  static void listen(void Function(bool connected) onChange) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'car') onChange(call.arguments == true);
    });
    _channel.invokeMethod<bool>('current').then((v) => onChange(v == true), onError: (_) {});
  }
}
