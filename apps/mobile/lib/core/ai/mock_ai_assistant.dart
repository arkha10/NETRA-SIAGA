import 'dart:async';

/// A reply from the AI assistant.
class AiAssistantReply {
  const AiAssistantReply(this.text, {this.intent, this.simulated = true});

  final String text;

  /// Optional normalized intent (e.g. `training`, `sos`).
  final String? intent;

  /// Marked true because this is a local mock standing in for the backend AI
  /// content service. Kept for transparency/UI labelling.
  final bool simulated;
}

/// Mock on-device AI assistant.
///
/// The hackathon MVP must demonstrate an AI assistant that reacts to voice
/// input without requiring a deployed model. This service stands in for the
/// optional backend AI content service (Agent 2, F-15) by producing contextual,
/// Indonesian replies after a short "thinking" delay. It is deterministic and
/// safe: it never fabricates official hazard data, never decides evacuation
/// actions, and never reveals sensitive location details.
class MockAiAssistant {
  Future<AiAssistantReply> respond(
    String userText, {
    String context = 'ready',
  }) async {
    // Simulate model latency so the UI can show a thinking state.
    await Future<void>.delayed(const Duration(milliseconds: 550));

    final t = userText.trim().toLowerCase();
    final text = _replyFor(t, context);
    return AiAssistantReply(text);
  }

  String _replyFor(String t, String context) {
    if (t.contains('minta bantuan') || t.contains('butuh bantuan') || t.contains('sos')) {
      return 'Siap. Saya dapat membantu mengirim permintaan bantuan darurat. '
          'Katakan "ya" untuk setuju, atau "tidak" untuk membatalkan.';
    }
    if (t.contains('latihan') || t.contains('belajar')) {
      return 'Anda dapat memilih dari beberapa latihan: mengenali landmark audio, '
          'tindakan saat gempa, atau cara meminta bantuan dengan jelas. '
          'Ucapkan "mulai latihan" untuk membuka katalog.';
    }
    if (t.contains('rute') || t.contains('evakuasi')) {
      return 'Saya akan menampilkan rute latihan yang sudah diverifikasi. '
          'Ingat, rute latihan bukan jaminan jalur aman.';
    }
    if (t.contains('status')) {
      return 'Saya akan memeriksa status bantuan terbaru Anda.';
    }
    if (t.contains('kontak')) {
      return 'Saya akan membuka daftar kontak tepercaya Anda.';
    }
    if (t.contains('fitur') || t.contains('bisa apa')) {
      return 'Saya bisa membantu Anda berlatih kesiapsiagaan, melatih rute, '
          'meminta bantuan darurat, melihat status bantuan, dan menghubungi '
          'kontak tepercaya. Ucapkan salah satu perintah tersebut.';
    }
    if (context == 'ask_role') {
      return 'Ucapkan "tunanetra" jika Anda penyandang tunanetra, atau '
          '"bantu" jika Anda ingin membantu warga tunanetra.';
    }
    if (context == 'ask_name') {
      return 'Baik. Untuk lanjut, sebutkan nama Anda.';
    }
    if (t.isEmpty) {
      return 'Saya belum mendengar apa pun. Silakan coba lagi.';
    }
    // Generic fallback that still feels conversational and helpful.
    return 'Saya memahami Anda ingin "$t". Saya dapat membantu Anda '
        'dengan latihan, rute, atau meminta bantuan darurat. '
        'Ucapkan "daftar fitur" untuk mendengar semua yang bisa saya lakukan.';
  }
}
