import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum OnboardingState { pending, done }

/// The first-launch onboarding: shown once, on a fresh install, never after
/// an update.
///
/// [check] runs first thing in `main`, before anything else writes
/// preferences. An install with no saved state yet is either brand new
/// (nothing saved, no log from an earlier run) or an update from a version
/// that had no onboarding (there is saved data): only the first gets the
/// onboarding. The answer is saved at once, so leaving halfway brings the
/// onboarding back on the next launch, and finishing it ends it for good.
///
/// The key is outside the settings backup, so restoring a backup never
/// brings the onboarding back or skips it.
class Onboarding {
  Onboarding._();

  static const key = 'onboarding.state';

  /// True when this launch shows the onboarding.
  static bool pending = false;

  /// What to do, from the saved state ([saved], null on a new or updated
  /// install) and whether the app has data from an earlier run.
  static OnboardingState decide({required String? saved, required bool hasData}) =>
      switch (saved) {
        'done' => OnboardingState.done,
        'pending' => OnboardingState.pending,
        _ => hasData ? OnboardingState.done : OnboardingState.pending,
      };

  static Future<void> check() async {
    try {
      final p = await SharedPreferences.getInstance();
      final saved = p.getString(key);
      final state = decide(
        saved: saved,
        hasData: saved == null && (p.getKeys().isNotEmpty || await _hasEarlierRun()),
      );
      pending = state == OnboardingState.pending;
      if (saved != state.name) await p.setString(key, state.name);
    } catch (e) {
      // Never block the app on this: without an answer, skip the onboarding.
      debugPrint('[Onboarding] check failed: $e');
      pending = false;
    }
  }

  /// Ends the onboarding for good.
  static Future<void> finish() async {
    pending = false;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(key, OnboardingState.done.name);
    } catch (e) {
      debugPrint('[Onboarding] save failed: $e');
    }
  }

  /// The app log is written on every run, so an existing log means the app
  /// ran before (checked before this run starts its own log).
  static Future<bool> _hasEarlierRun() async {
    final dir = '${(await getApplicationSupportDirectory()).path}/logs';
    return await File('$dir/app.log').exists() || await File('$dir/app.prev.log').exists();
  }
}
