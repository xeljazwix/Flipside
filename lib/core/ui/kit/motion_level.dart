import 'package:flutter/widgets.dart';

/// How much the app moves (Settings, Appearance). The order is saved.
enum MotionLevel {
  full('Full'),

  /// Fades only: nothing slides, grows or bounces.
  reduced('Reduced'),

  /// Pages and lists show at once.
  off('Off');

  const MotionLevel(this.label);
  final String label;

  /// The user's choice, set by the app root before it builds.
  static MotionLevel chosen = full;

  /// What to do here: the choice, or [reduced] when the phone itself asks for
  /// less motion.
  static MotionLevel of(BuildContext context) =>
      chosen == full && (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ? reduced : chosen;
}
