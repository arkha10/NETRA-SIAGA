import 'dart:async';

import 'package:api_contracts/api_contracts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai/mock_ai_assistant.dart';
import '../api/api_repository.dart';
import '../audio/speech_priority.dart';
import '../audio/speech_service.dart';
import '../providers.dart';
import '../speech/speech_recognition_service.dart';
import 'voice_assistant_state.dart';
import 'voice_command_parser.dart';

/// Internal conversation mode.
enum _Mode { askRole, askName, ready, sosConfirm }

/// Voice assistant controller.
///
/// Drives the full first-run + blind-mode voice experience:
///  - greets with speech,
///  - collects role (and name for blind users) via voice,
///  - stays in a persistent voice session where spoken commands map to
///    intents, which bubble up as [navigationRequests] for the shell to run.
class VoiceAssistantController extends StateNotifier<VoiceAssistantState> {
  VoiceAssistantController({
    required SpeechService speech,
    required SpeechRecognitionService stt,
    // `api` is reserved for backend AI-assistant integration (Agent 2).
    // ignore: unused_element_parameter
    ApiRepository? api,
    required SessionController session,
  })  : _speech = speech,
        _stt = stt,
        _session = session,
        super(const VoiceAssistantState()) {
    _init();
  }

  final SpeechService _speech;
  final SpeechRecognitionService _stt;
  final SessionController _session;
  final MockAiAssistant _ai = MockAiAssistant();

  _Mode _mode = _Mode.askRole;
  String _lastSaid = '';

  final _navController = StreamController<String>.broadcast();

  /// Stream of navigation requests (router paths).
  Stream<String> get navigationRequests => _navController.stream;

  Future<void> _init() async {
    await _speech.initialize();
    await _stt.initialize();
    state = state.copyWith(ready: true);
    _greet();
  }

  Future<void> _greet() async {
    _mode = _Mode.askRole;
    await _speech.speakQueue([
      'Selamat datang di NETRA SIAGA. Saya asisten suara Anda.',
      'Apakah Anda penyandang tunanetra yang membutuhkan edukasi dan bantuan, '
          'atau orang yang dapat melihat dan ingin membantu?',
      'Ucapkan tunanetra, atau bantu.',
    ], priority: SpeechPriority.training);
    state = state.copyWith(
      stage: VoiceStage.speaking,
      lastResponse: 'Ucapkan tunanetra, atau bantu.',
    );
  }

  // ------------------------------------------------------------------
  // Listening control
  // ------------------------------------------------------------------
  Future<bool> startListening() async {
    if (_stt.isListening) return true;

    // Stop any ongoing TTS so it does not interfere with the microphone.
    await _speech.stop();

    state = state.copyWith(stage: VoiceStage.listening, lastTranscript: '');
    final ok = await _stt.listen(onResult: _onRecognized);
    if (!ok) {
      _say('Maaf, saya tidak dapat mendengar. Pastikan izin mikrofon aktif, '
          'lalu coba lagi.');
    }
    return ok;
  }

  Future<void> stopListening() async {
    await _stt.stop();
  }

  void _onRecognized(String text) {
    _lastSaid = text;
    state = state.copyWith(lastTranscript: text, stage: VoiceStage.processing);
    _process(text);
  }

  // ------------------------------------------------------------------
  // Processing
  // ------------------------------------------------------------------
  Future<void> _process(String text) async {
    final intent = VoiceCommandParser.parse(text, awaitingRole: _mode == _Mode.askRole);

    if (_mode == _Mode.askRole) {
      await _handleRole(intent);
      return;
    }
    if (_mode == _Mode.askName) {
      await _handleName(text);
      return;
    }

    await _handleCommand(intent, text);
  }

  Future<void> _handleRole(VoiceIntent intent) async {
    switch (intent.type) {
      case VoiceIntent.roleBlind:
        _mode = _Mode.askName;
        await _speech.speakQueue([
          'Baik. Anda tunanetra. Siapa nama Anda?',
        ], priority: SpeechPriority.training);
        state = state.copyWith(lastResponse: 'Sebutkan nama Anda.');
      case VoiceIntent.roleHelper:
        if (!await _safeSetRole(AppRole.helper)) return;
        _mode = _Mode.ready;
        state = state.copyWith(roleConfirmed: true);
        await _speech.speak(
          'Terima kasih. Saya akan membuka aplikasi penolong untuk Anda.',
          priority: SpeechPriority.training,
        );
        _emitNav('/helper/home');
      default:
        await _speech.speak(
          'Maaf, saya belum memahami. Ucapkan tunanetra, atau bantu.',
          priority: SpeechPriority.training,
        );
    }
  }

  Future<void> _handleName(String raw) async {
    final name = _cleanName(raw);
    if (name.isEmpty) {
      await _speech.speak('Maaf, saya belum mendengar nama Anda. Ucapkan lagi.',
          priority: SpeechPriority.training);
      return;
    }
    if (!await _safeSetRole(AppRole.blindUser)) return;
    _mode = _Mode.ready;
    state = state.copyWith(roleConfirmed: true);
    await _speech.speakQueue([
      'Terima kasih, $name.',
      'Anda dapat mengucapkan "daftar fitur" untuk mendengar semua fitur, '
          'atau langsung ucapkan perintah seperti "minta bantuan", '
          '"mulai latihan", "rute", atau "status bantuan".',
    ], priority: SpeechPriority.training);
    _emitNav('/blind/voice');
  }

  Future<void> _handleCommand(VoiceIntent intent, String raw) async {
    switch (intent.type) {
      case VoiceIntent.featureList:
        await _speech.speakQueue([
          'Ini fitur yang tersedia.',
          'Satu, minta bantuan darurat.',
          'Dua, mulai latihan kesiapsiagaan.',
          'Tiga, latihan rute saya.',
          'Empat, status bantuan.',
          'Lima, kontak tepercaya.',
          'Enam, pengaturan.',
          'Ucapkan nama fitur untuk menggunakannya.',
        ], priority: SpeechPriority.secondary);
        state = state.copyWith(lastResponse: 'Daftar fitur telah dibacakan.');
      case VoiceIntent.sos:
        _mode = _Mode.sosConfirm;
        await _speech.speak(
          'Anda meminta bantuan darurat. Permintaan akan dikirim ke penolong '
              'terverifikasi. Setujui dengan mengucapkan "ya", atau "tidak" '
              'untuk membatalkan.',
          priority: SpeechPriority.sos,
        );
        state = state.copyWith(lastResponse: 'Konfirmasi SOS.');
      case VoiceIntent.sosConfirm:
        final confirm = intent.data['confirm'] == true;
        _mode = _Mode.ready;
        if (confirm) {
          await _speech.speak('Mengirim permintaan bantuan. Tunggu konfirmasi.',
              priority: SpeechPriority.sos);
          _emitNav('/blind/sos/new');
        } else {
          await _speech.speak('Permintaan bantuan dibatalkan.',
              priority: SpeechPriority.sos);
          state = state.copyWith(lastResponse: 'SOS dibatalkan.');
        }
      case VoiceIntent.training:
        await _speech.speak('Membuka katalog latihan.',
            priority: SpeechPriority.secondary);
        _emitNav('/blind/training');
      case VoiceIntent.routes:
        await _speech.speak('Membuka rute latihan Anda.',
            priority: SpeechPriority.secondary);
        _emitNav('/blind/routes');
      case VoiceIntent.status:
        await _speech.speak('Membuka status bantuan.',
            priority: SpeechPriority.secondary);
        _emitNav('/blind/contacts');
      case VoiceIntent.contacts:
        await _speech.speak('Membuka kontak tepercaya.',
            priority: SpeechPriority.secondary);
        _emitNav('/blind/contacts');
      case VoiceIntent.settings:
        await _speech.speak('Membuka pengaturan.',
            priority: SpeechPriority.secondary);
        _emitNav('/blind/settings');
      case VoiceIntent.repeat:
        await _speech.speak(_lastSaid.isEmpty ? 'Maaf, saya belum punya teks untuk diulang.' : 'Anda tadi mengucapkan: $_lastSaid',
            priority: SpeechPriority.secondary);
      case VoiceIntent.stopSpeaking:
        await _speech.stop();
      case VoiceIntent.exit:
        await _speech.speak('Kembali ke awal. Sampai jumpa.',
            priority: SpeechPriority.secondary);
        _emitNav('/onboarding/voice');
      case VoiceIntent.help:
        await _speech.speak(
          'Ucapkan perintah seperti "daftar fitur", "minta bantuan", '
              '"mulai latihan", atau "status bantuan".',
          priority: SpeechPriority.secondary,
        );
      default:
        // Let the AI assistant react to unhandled input. It simulates a
        // brief thinking phase so the app visibly "responds" to voice.
        state = state.copyWith(stage: VoiceStage.processing);
        final reply = await _ai.respond(raw);
        state = state.copyWith(lastResponse: reply.text, stage: VoiceStage.speaking);
        await _speech.speak(reply.text, priority: SpeechPriority.secondary);
    }
  }

  // ------------------------------------------------------------------
  // Helpers
  // ------------------------------------------------------------------
  Future<void> _say(String text) async {
    state = state.copyWith(lastResponse: text, stage: VoiceStage.speaking);
    await _speech.speak(text, priority: SpeechPriority.training);
  }

  /// Safe role set: reports a clear voice error if the backend is unreachable.
  Future<bool> _safeSetRole(AppRole role) async {
    try {
      await _session.setRole(role);
      return true;
    } catch (_) {
      await _speech.speak(
        'Maaf, saya tidak dapat terhubung ke server. Pastikan koneksi '
            'internet aktif, lalu coba lagi.',
        priority: SpeechPriority.training,
      );
      state = state.copyWith(stage: VoiceStage.error);
      return false;
    }
  }

  void _emitNav(String route) {
    if (!_navController.isClosed) _navController.add(route);
  }

  String _cleanName(String raw) {
    final t = raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), ' ').trim();
    if (t.isEmpty) return '';
    if (t.startsWith('nama saya ')) return t.substring(9).trim();
    if (t.startsWith('nama ')) return t.substring(5).trim();
    return t;
  }

  @override
  void dispose() {
    _navController.close();
    _stt.dispose();
    super.dispose();
  }
}
