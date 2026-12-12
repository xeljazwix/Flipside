import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Launcher icon variants. Each is an `<activity-alias>` in the manifest, switched by
/// `AppIcons.kt`. Colors match the `ic_icon_<id>_*.xml` drawables.
enum AppIconVariant {
  classic(
    'Classic',
    native: 'Classic',
    background: [Color(0xFFE3E8EE), Color(0xFFD8DDE4)],
    shell: Color(0xFF8C8EFF),
    molded: true,
  ),
  flat(
    'Flat',
    native: 'Flat',
    background: [Color(0xFFE3E8EE), Color(0xFFD8DDE4)],
    shell: Color(0xFF8C8EFF),
    window: Color(0xFFDADBFF),
  ),
  night(
    'Night',
    native: 'Night',
    background: [Color(0xFF2B2F38), Color(0xFF1A1C21)],
    shell: Color(0xFF999AF2),
    window: Color(0xFFDEDFFB),
  ),
  periwinkle(
    'Periwinkle',
    native: 'Periwinkle',
    background: [Color(0xFF9A9CFF), Color(0xFF7C7EF2)],
    shell: Colors.white,
    oneColor: true,
  ),
  mono(
    'Mono',
    native: 'Mono',
    background: [Color(0xFF0B0B0D), Color(0xFF000000)],
    shell: Colors.white,
    oneColor: true,
  ),
  sideB(
    'Side B',
    native: 'SideB',
    background: [Color(0xFFEDEEF1), Color(0xFFDDE1E7)],
    shell: Color(0xFF232733),
    oneColor: true,
    flipped: true,
  );

  const AppIconVariant(
    this.label, {
    required this.native,
    required this.background,
    required this.shell,
    this.window,
    this.molded = false,
    this.oneColor = false,
    this.flipped = false,
  });

  final String label;

  /// Alias suffix in the manifest (`.Icon<native>`).
  final String native;

  final List<Color> background;

  final Color shell;

  /// Window color; null means the shell tinted toward white (the mark's
  /// default) or, for [oneColor], the background showing through.
  final Color? window;

  final bool molded;

  /// One color: the window and the reel hubs are cut out of it.
  final bool oneColor;

  /// Side B: the cassette has turned over (the right reel is full).
  final bool flipped;
}

class AppIconNotifier extends StateNotifier<AppIconVariant> {
  AppIconNotifier() : super(AppIconVariant.classic) {
    _load();
  }

  static const _channel = MethodChannel('com.flipside/icon');

  Future<void> _load() async {
    try {
      final name = await _channel.invokeMethod<String>('current');
      final v = AppIconVariant.values.where((v) => v.native == name).firstOrNull;
      if (v != null && mounted) state = v;
    } catch (_) {
      // Not on Android: keep Classic.
    }
  }

  /// Picks [v]. The launcher icon changes once the app goes to the
  /// background (changing it in the foreground can close the app).
  Future<bool> select(AppIconVariant v) async {
    try {
      await _channel.invokeMethod('set', {'variant': v.native});
      state = v;
      return true;
    } catch (_) {
      return false;
    }
  }
}

final appIconProvider =
    StateNotifierProvider<AppIconNotifier, AppIconVariant>((ref) => AppIconNotifier());
