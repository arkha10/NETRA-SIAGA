import 'package:flutter_test/flutter_test.dart';
import 'package:netra_siaga_mobile/core/ai/mock_ai_assistant.dart';

void main() {
  test('AI replies conversationally and never empty', () async {
    final ai = MockAiAssistant();
    for (final input in [
      'saya ingin tahu fiturnya',
      'tolong bantu saya',
      'apa yang bisa dilakukan',
      'halo asisten',
    ]) {
      final reply = await ai.respond(input);
      expect(reply.text.trim(), isNotEmpty);
      expect(reply.simulated, isTrue);
    }
  });

  test('AI contextual reply for request help', () async {
    final ai = MockAiAssistant();
    final reply = await ai.respond('minta bantuan sekarang');
    expect(reply.text.toLowerCase(), contains('permintaan bantuan'));
  });
}
