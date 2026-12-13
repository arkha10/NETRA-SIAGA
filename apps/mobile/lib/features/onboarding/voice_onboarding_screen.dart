import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../shared/widgets/app_scaffold.dart';

/// Voice-first onboarding (first run).
///
/// The assistant greets with speech and collects role/name via voice.
/// Minimal visual elements only; no signed-in flow is required. A large
/// listen button lets the user speak.
class VoiceOnboardingScreen extends ConsumerStatefulWidget {
  const VoiceOnboardingScreen({super.key});

  @override
  ConsumerState<VoiceOnboardingScreen> createState() =>
      _VoiceOnboardingScreenState();
}

class _VoiceOnboardingScreenState extends ConsumerState<VoiceOnboardingScreen> {
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    // The voice assistant is created by the provider; it greets on init.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = ref.read(voiceAssistantProvider.notifier).navigationRequests;
      nav.listen((route) {
        if (mounted) context.go(route);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final assistantState = ref.watch(voiceAssistantProvider);
    return NetraScaffold(
      title: 'NETRA SIAGA',
      offlineBanner: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Asisten suara akan memandu Anda.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          Text(
            assistantState.lastResponse,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 20),
          _MicButton(
            listening: _listening,
            onToggle: _toggleListening,
          ),
          const SizedBox(height: 16),
          Text(
            assistantState.lastTranscript.isEmpty
                ? ''
                : 'Anda berkata: "${assistantState.lastTranscript}"',
            textAlign: TextAlign.center,
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
          const SizedBox(height: 24),
          const Text(
            'Anda dapat mengetuk tombol mikrofon lalu berbicara. '
            'Contoh: "tunanetra" atau "bantu".',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleListening() async {
    final assistant = ref.read(voiceAssistantProvider.notifier);
    if (_listening) {
      await assistant.stopListening();
      setState(() => _listening = false);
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
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: listening
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.secondaryContainer,
          ),
          child: Icon(
            listening ? Icons.graphic_eq : Icons.mic,
            size: 56,
            color: listening ? Colors.white : null,
          ),
        ),
      ),
    );
  }
}
