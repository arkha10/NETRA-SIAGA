import 'package:flutter/material.dart';

/// Helpers to keep the semantics tree meaningful for TalkBack (AGENT_1 §6.1).

/// Adds a semantic label/hint to a widget subtree.
Semantics semanticsLabel({
  required String label,
  String? hint,
  bool button = false,
  bool liveRegion = false,
  required Widget child,
}) {
  return Semantics(
    label: label,
    hint: hint,
    button: button,
    liveRegion: liveRegion,
    child: child,
  );
}
