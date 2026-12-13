import 'package:flutter/material.dart';

/// A reusable control row for pause / resume / repeat / stop / next and a
/// speech-rate quick setting. All buttons carry semantics labels.
class SpeechControls extends StatelessWidget {
  const SpeechControls({
    super.key,
    required this.onPause,
    required this.onResume,
    required this.onRepeat,
    required this.onStop,
    this.onNext,
    this.onPrevious,
    this.isPaused = false,
    this.rate = 1.0,
    this.onRateChanged,
    this.showRate = true,
  });

  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onRepeat;
  final VoidCallback onStop;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;
  final bool isPaused;
  final double rate;
  final ValueChanged<double>? onRateChanged;
  final bool showRate;

  Widget _iconButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool emphasized = false,
  }) {
    final button = IconButton(
      onPressed: onTap,
      icon: Icon(icon, size: 32),
      iconSize: 32,
      style: IconButton.styleFrom(
        minimumSize: const Size(64, 64),
        backgroundColor:
            emphasized ? Colors.blueGrey.shade800 : Colors.transparent,
        foregroundColor: emphasized ? Colors.white : null,
      ),
      tooltip: label,
    );
    return Semantics(label: label, button: true, child: button);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            if (onPrevious != null)
              _iconButton(
                  icon: Icons.skip_previous,
                  label: 'Instruksi sebelumnya',
                  onTap: onPrevious!),
            if (isPaused)
              _iconButton(
                  icon: Icons.play_arrow,
                  label: 'Lanjutkan',
                  onTap: onResume,
                  emphasized: true)
            else
              _iconButton(
                  icon: Icons.pause,
                  label: 'Jeda',
                  onTap: onPause,
                  emphasized: true),
            _iconButton(
                icon: Icons.replay,
                label: 'Ulangi',
                onTap: onRepeat),
            _iconButton(
                icon: Icons.stop,
                label: 'Berhenti',
                onTap: onStop),
            if (onNext != null)
              _iconButton(
                  icon: Icons.skip_next,
                  label: 'Instruksi berikutnya',
                  onTap: onNext!),
          ],
        ),
        if (showRate && onRateChanged != null)
          Semantics(
            label: 'Kecepatan bicara ${rate.toStringAsFixed(1)}x',
            child: Row(
              children: [
                const SizedBox(width: 24),
                const Text('Lambat'),
                Expanded(
                  child: Slider(
                    value: rate,
                    min: 0.5,
                    max: 2.0,
                    divisions: 6,
                    label: '${rate.toStringAsFixed(1)}x',
                    onChanged: (v) => onRateChanged!(v),
                  ),
                ),
                const Text('Cepat'),
                const SizedBox(width: 24),
              ],
            ),
          ),
      ],
    );
  }
}
