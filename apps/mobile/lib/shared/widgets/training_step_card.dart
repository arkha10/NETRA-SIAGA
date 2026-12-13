import 'package:flutter/material.dart';

/// A single training step card (title, instruction, expected action, note).
class TrainingStepCard extends StatelessWidget {
  const TrainingStepCard({
    super.key,
    required this.stepNumber,
    required this.instruction,
    this.expectedAction,
    this.supervisionNote,
    this.selected = false,
    this.onTap,
  });

  final int stepNumber;
  final String instruction;
  final String? expectedAction;
  final String? supervisionNote;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semanticsLabel = 'Langkah $stepNumber. $instruction'
        '${expectedAction != null ? '. Tindakan: $expectedAction' : ''}'
        '${supervisionNote != null ? '. Catatan: $supervisionNote' : ''}';
    return Semantics(
      label: semanticsLabel,
      selected: selected,
      button: onTap != null,
      child: Card(
        shape: selected
            ? RoundedRectangleBorder(
                side: BorderSide(color: theme.colorScheme.primary, width: 2),
                borderRadius: BorderRadius.circular(16),
              )
            : null,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Langkah $stepNumber',
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: theme.colorScheme.primary)),
                const SizedBox(height: 6),
                Text(instruction, style: theme.textTheme.bodyLarge),
                if (expectedAction != null) ...[
                  const SizedBox(height: 8),
                  Text('Tindakan: $expectedAction',
                      style: theme.textTheme.bodyMedium),
                ],
                if (supervisionNote != null) ...[
                  const SizedBox(height: 8),
                  Text('Catatan pengawasan: $supervisionNote',
                      style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
