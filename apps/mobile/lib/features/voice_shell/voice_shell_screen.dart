import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../shared/widgets/app_scaffold.dart';

/// Voice shell — the blind user's primary surface.
///
/// Nearly all interaction happens by voice. The screen is intentionally
/// minimal: a large listen button, live transcript, and the assistant's last
/// spoken response framed as text for assistive-tech fallback.
class VoiceShellScreen extends ConsumerStatefulWidget {
  const VoiceShellScreen({super.key});

  @override
  ConsumerState<VoiceShellScreen> createState() => _VoiceShellScreenState();
}

class _VoiceShellScreenState extends ConsumerState<VoiceShellScreen> {
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(voiceAssistantProvider.notifier).navigationRequests.listen((route) {
        if (mounted && route != '/blind/voice') context.go(route);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final assistantState = ref.watch(voiceAssistantProvider);
    return NetraScaffold(
      title: 'NETRA SIAGA',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Text(
            assistantState.lastResponse.isEmpty
                ? 'Saya siap. Ucapkan perintah Anda.'
                : assistantState.lastResponse,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18),
          ),
          const SizedBox(height: 24),
          Center(
            child: _MicButton(
              listening: _listening,
              onToggle: _toggleListening,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            assistantState.lastTranscript.isEmpty
                ? ''
                : 'Anda berkata: "${assistantState.lastTranscript}"',
            textAlign: TextAlign.center,
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
          const Spacer(),
          Text(
            'Ucapkan "daftar fitur" untuk mendengar semua fitur.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _toggleListening() async {
    final assistant = ref.read(voiceAssistantProvider.notifier);
    if (_listening) {
      await assistant.stopListening();
      if (mounted) setState(() => _listening = false);
    } else {
      final started = await assistant.startListening();
      if (mounted && started) setState(() => _listening = true);
    }
  }
}

class _MicButton extends StatelessWidget {
  const _MicButton({required this.listening, required this.onToggle});

  final bool listening;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: listening ? 'Berhenti mendengarkan' : 'Mulai berbicara',
      button: true,
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(80),
        child: Container(
          width: 140,
          height: 140,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: listening
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.secondaryContainer,
          ),
          child: Icon(
            listening ? Icons.graphic_eq : Icons.mic,
            size: 64,
            color: listening ? Colors.white : null,
          ),
        ),
      ),
    );
  }
}
