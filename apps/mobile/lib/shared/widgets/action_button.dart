import 'package:flutter/material.dart';

import '../../core/haptics/haptic_service.dart';

/// Large, accessible primary action button (AGENT_1 §5.5).
///
/// Minimum touch target ~80dp, semantic label/hint, loading state, optional
/// haptic feedback on tap.
class PrimaryActionButton extends StatelessWidget {
  const PrimaryActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.hint,
    this.icon,
    this.loading = false,
    this.filled = true,
    this.semanticButton = true,
    this.hapticService,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? hint;
  final IconData? icon;
  final bool loading;
  final bool filled;
  final bool semanticButton;
  final HapticService? hapticService;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    final icon = this.icon;
    final content = loading
        ? const SizedBox(
            height: 24,
            width: 24,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 28),
                const SizedBox(width: 12),
              ],
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          );

    final button = FilledButton(
      onPressed: enabled
          ? () {
              hapticService?.tap();
              onPressed!();
            }
          : null,
      style: FilledButton.styleFrom(
        minimumSize: const Size(double.infinity, 72),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: content,
    );

    return Semantics(
      label: label,
      hint: hint,
      button: semanticButton,
      enabled: enabled,
      child: button,
    );
  }
}
