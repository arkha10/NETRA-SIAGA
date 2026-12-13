/// Build-time configuration.
///
/// - The app never stores MAGMA credentials. Backend URL is configurable via
///   `--dart-define=API_BASE_URL=...` and defaults to local mock mode.
/// - The demo toggle is explicitly dev-only; it can never be enabled by a
///   normal runtime flag in the UI.
class AppConfig {
  AppConfig._();

  static const String appName = 'NETRA SIAGA';
  static const String disClaimer = 'NETRA SIAGA bukan kanal peringatan resmi PVMBG.';
  static const String sourceLabel = 'MAGMA Indonesia, PVMBG';

  /// Backend base URL (the NETRA SIAGA backend, NOT MAGMA directly).
  /// Empty => use MockApiClient.
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  /// Dev/demo mode. Force-on for this hackathon build; contains no secrets.
  static const bool demoMode = true;

  static bool get useMockApi => apiBaseUrl.isEmpty;
}
