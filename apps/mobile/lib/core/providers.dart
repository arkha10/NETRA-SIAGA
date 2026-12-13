import 'package:api_contracts/api_contracts.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_repository.dart';
import 'api/http_api_client.dart';
import 'api/mock_api_client.dart';
import 'audio/speech_service.dart';
import 'audio/system_tts_speech_service.dart';
import 'haptics/haptic_service.dart';
import 'offline/offline_store.dart';
import 'settings/app_config.dart';
import 'speech/speech_recognition_service.dart';
import 'voice/voice_assistant_controller.dart';
import 'voice/voice_assistant_state.dart';

/// Single source of the repository. Backed by mock until backend's backend
/// is available. Never returns a MAGMA-direct client.
final apiRepositoryProvider = Provider<ApiRepository>((ref) {
  if (AppConfig.useMockApi) {
    return MockApiClient();
  }
  return HttpApiClient(AppConfig.apiBaseUrl.trim());
});

/// Offline SQLite store (opened lazily).
final offlineStoreProvider = FutureProvider<OfflineStore>((ref) async {
  return OfflineStore.open();
});

/// TTS service.
final speechServiceProvider = Provider<SpeechService>((ref) {
  return SystemTtsSpeechService();
});

/// Haptic service (respects accessibility profile toggle via [hapticEnabledProvider]).
final hapticServiceProvider = Provider<HapticService>((ref) {
  return HapticService();
});

/// Speech-to-text (voice input) service.
final speechRecognitionProvider = Provider<SpeechRecognitionService>((ref) {
  return SpeechRecognitionService();
});

/// Voice assistant (first-run greeting + voice navigation for blind mode).
final voiceAssistantProvider =
    StateNotifierProvider<VoiceAssistantController, VoiceAssistantState>((ref) {
  return VoiceAssistantController(
    speech: ref.watch(speechServiceProvider),
    stt: ref.watch(speechRecognitionProvider),
    api: ref.watch(apiRepositoryProvider),
    session: ref.watch(sessionProvider.notifier),
  );
});

final hapticEnabledProvider = StateProvider<bool>((ref) => true);

/// Online/offline stream.
final connectivityProvider = StreamProvider<bool>((ref) async* {
  final connectivity = Connectivity();
  yield true; // optimistic default until first event
  await for (final result in connectivity.onConnectivityChanged) {
    yield result.any((r) => r != ConnectivityResult.none);
  }
});

/// Current session (user + role + accessibility profile).
class AppSession {
  const AppSession({
    required this.user,
    required this.accessibility,
    this.initialized = false,
    this.onboarded = false,
  });

  final UserProfile user;
  final AccessibilityProfile accessibility;
  final bool initialized;

  /// True once the voice assistant completed first-run onboarding.
  final bool onboarded;

  AppSession copyWith({
    UserProfile? user,
    AccessibilityProfile? accessibility,
    bool? initialized,
    bool? onboarded,
  }) {
    return AppSession(
      user: user ?? this.user,
      accessibility: accessibility ?? this.accessibility,
      initialized: initialized ?? this.initialized,
      onboarded: onboarded ?? this.onboarded,
    );
  }
}

class SessionController extends StateNotifier<AppSession> {
  SessionController(this._api) : super(const AppSession(
      user: UserProfile(
        id: '',
        displayName: '',
        role: AppRole.blindUser,
      ),
      accessibility: AccessibilityProfile(),
      initialized: false)) {
    _load();
  }

  final ApiRepository _api;
  static const _onboardedKey = 'netra.onboarded';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final onboarded = prefs.getBool(_onboardedKey) ?? false;
      final user = onboarded ? await _api.getMe() : null;
      final acc = await _api.getAccessibility();
      state = AppSession(
        user: user ?? state.user,
        accessibility: acc,
        initialized: true,
        onboarded: onboarded,
      );
    } catch (_) {
      // Never leave the app stuck on the bootstrap spinner. Even if storage
      // or the API fails, mark as initialized so the router can move on.
      state = state.copyWith(initialized: true);
    }
  }

  Future<void> setRole(AppRole role) async {
    final user = await _api.setRole(role);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardedKey, true);
    state = state.copyWith(user: user, onboarded: true);
  }

  Future<void> updateAccessibility(AccessibilityProfile profile) async {
    await _api.putAccessibility(profile);
    state = state.copyWith(accessibility: profile);
  }
}

final sessionProvider =
    StateNotifierProvider<SessionController, AppSession>((ref) {
  final api = ref.watch(apiRepositoryProvider);
  return SessionController(api);
});
