import 'package:flutter/services.dart';

/// Haptic feedback patterns (AGENT_1 §6.3).
///
/// Every haptic pattern has an audio/semantics counterpart in the UI.
/// The service is disabled when [enabled] is false or the device has no
/// vibrator support.
class HapticService {
  HapticService({this.enabled = true});

  bool enabled;

  Future<void> tap() async {
    if (!enabled) return;
    await HapticFeedback.selectionClick();
  }

  Future<void> success() async {
    if (!enabled) return;
    await HapticFeedback.mediumImpact();
  }

  Future<void> sosSent() async {
    if (!enabled) return;
    // Distinct long pattern: three medium taps over ~600 ms.
    await _patternMedium(3, const Duration(milliseconds: 180));
  }

  Future<void> helperArrived() async {
    if (!enabled) return;
    await HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await HapticFeedback.heavyImpact();
  }

  Future<void> error() async {
    if (!enabled) return;
    await HapticFeedback.vibrate();
  }

  Future<void> _patternMedium(int count, Duration gap) async {
    for (var i = 0; i < count; i++) {
      await HapticFeedback.mediumImpact();
      if (i < count - 1) {
        await Future<void>.delayed(gap);
      }
    }
  }
}
