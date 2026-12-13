/// Intent returned by [VoiceCommandParser].
class VoiceIntent {
  const VoiceIntent(this.type, {this.data = const {}});

  final String type;
  final Map<String, dynamic> data;

  static const welcome = 'welcome';
  static const roleBlind = 'role_blind';
  static const roleHelper = 'role_helper';
  static const featureList = 'feature_list';
  static const sos = 'sos';
  static const sosConfirm = 'sos_confirm';
  static const training = 'training';
  static const routes = 'routes';
  static const status = 'status';
  static const contacts = 'contacts';
  static const settings = 'settings';
  static const repeat = 'repeat';
  static const stopSpeaking = 'stop_speaking';
  static const exit = 'exit';
  static const help = 'help';
  static const none = 'none';
}

/// Lightweight rule-based intent parser for Indonesian voice commands.
///
/// This is the offline fallback used in mock mode. When a backend AI
/// assistant endpoint exists (Agent 2), the same intents can be produced by
/// the server; parsing stays a pure function so it is unit-testable.
class VoiceCommandParser {
  /// Returns a [VoiceIntent] for spoken [text].
  static VoiceIntent parse(String text, {bool awaitingRole = false}) {
    final t = _normalize(text);
    if (t.isEmpty) return const VoiceIntent(VoiceIntent.none);

    if (awaitingRole) return _parseRole(t);

    // Confirm / deny first. Uses whole-word matching so "saya" does not
    // match "ya", and "rute saya" is not read as a confirmation.
    if (_hasAnyWord(t, ['iya', 'ya', 'benar', 'betul', 'setuju', 'kirim'])) {
      return const VoiceIntent(VoiceIntent.sosConfirm, data: {'confirm': true});
    }
    if (_hasAnyWord(t, ['tidak', 'belum', 'batal', 'jangan', 'nggak'])) {
      return const VoiceIntent(VoiceIntent.sosConfirm, data: {'confirm': false});
    }

    if (_matchesAny(t, ['daftar fitur', 'fitur apa', 'apa fitur', 'list fitur', 'fitur'])) {
      return const VoiceIntent(VoiceIntent.featureList);
    }
    if (_matchesAny(t, ['minta bantuan', 'butuh bantuan', 'tolong', 'sos', 'darurat', 'bantuan sekarang'])) {
      return const VoiceIntent(VoiceIntent.sos);
    }
    if (_matchesAny(t, ['mulai latihan', 'latihan', 'belajar', 'eduksi', 'materi'])) {
      return const VoiceIntent(VoiceIntent.training);
    }
    if (_matchesAny(t, ['rute', 'latihan rute', 'rute saya', 'evakuasi'])) {
      return const VoiceIntent(VoiceIntent.routes);
    }
    if (_matchesAny(t, ['status bantuan', 'status', 'perkembangan', 'progres bantuan'])) {
      return const VoiceIntent(VoiceIntent.status);
    }
    if (_matchesAny(t, ['kontak tepercaya', 'kontak', 'keluarga', 'hubungi kontak'])) {
      return const VoiceIntent(VoiceIntent.contacts);
    }
    if (_matchesAny(t, ['pengaturan', 'pengaturan suara', 'setting', 'kecepatan bicara', 'getaran', 'vibrasi'])) {
      return const VoiceIntent(VoiceIntent.settings);
    }
    if (_matchesAny(t, ['ulangi', 'ulang', 'ulang lagi', 'bilang lagi'])) {
      return const VoiceIntent(VoiceIntent.repeat);
    }
    if (_matchesAny(t, ['berhenti', 'stop', 'diam', 'sudah cukup'])) {
      return const VoiceIntent(VoiceIntent.stopSpeaking);
    }
    if (_matchesAny(t, ['keluar', 'ganti peran', 'logout', 'kembali ke awal'])) {
      return const VoiceIntent(VoiceIntent.exit);
    }
    if (_matchesAny(t, ['bantuan', 'tolong saya', 'apa yang bisa', 'cara pakai'])) {
      return const VoiceIntent(VoiceIntent.help);
    }

    return const VoiceIntent(VoiceIntent.none);
  }

  static VoiceIntent _parseRole(String t) {
    if (_matchesAny(t, ['tunanetra', 'buta', 'tuna netra', 'tak bisa melihat', 'tidak bisa melihat', 'penyandang'])) {
      return const VoiceIntent(VoiceIntent.roleBlind);
    }
    if (_matchesAny(t, ['bantu', 'menolong', 'penolong', 'bisa melihat', 'dapat melihat', 'helper', 'relawan', 'tetangga'])) {
      return const VoiceIntent(VoiceIntent.roleHelper);
    }
    return const VoiceIntent(VoiceIntent.none);
  }

  static bool _matchesAny(String text, List<String> phrases) {
    for (final p in phrases) {
      if (text.contains(_normalize(p))) return true;
    }
    return false;
  }

  static bool _hasAnyWord(String text, List<String> words) {
    final tokens = text.split(' ');
    return words.any(tokens.contains);
  }

  static String _normalize(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}
