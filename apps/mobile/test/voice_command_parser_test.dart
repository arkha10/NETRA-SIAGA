import 'package:flutter_test/flutter_test.dart';
import 'package:netra_siaga_mobile/core/voice/voice_command_parser.dart';

void main() {
  test('role parsing', () {
    expect(VoiceCommandParser.parse('tunanetra', awaitingRole: true).type,
        VoiceIntent.roleBlind);
    expect(VoiceCommandParser.parse('saya buta', awaitingRole: true).type,
        VoiceIntent.roleBlind);
    expect(VoiceCommandParser.parse('bantu', awaitingRole: true).type,
        VoiceIntent.roleHelper);
    expect(VoiceCommandParser.parse('saya bisa melihat', awaitingRole: true).type,
        VoiceIntent.roleHelper);
    expect(VoiceCommandParser.parse('halo', awaitingRole: true).type,
        VoiceIntent.none);
  });

  test('feature list command', () {
    expect(VoiceCommandParser.parse('daftar fitur').type,
        VoiceIntent.featureList);
    expect(VoiceCommandParser.parse('fitur apa saja').type,
        VoiceIntent.featureList);
  });

  test('SOS command', () {
    expect(VoiceCommandParser.parse('minta bantuan').type, VoiceIntent.sos);
    expect(VoiceCommandParser.parse('tolong saya darurat').type, VoiceIntent.sos);
  });

  test('training / routes / status / contacts / settings', () {
    expect(VoiceCommandParser.parse('mulai latihan').type, VoiceIntent.training);
    expect(VoiceCommandParser.parse('rute saya').type, VoiceIntent.routes);
    expect(VoiceCommandParser.parse('status bantuan').type, VoiceIntent.status);
    expect(VoiceCommandParser.parse('kontak tepercaya').type, VoiceIntent.contacts);
    expect(VoiceCommandParser.parse('pengaturan').type, VoiceIntent.settings);
  });

  test('confirm / deny', () {
    final yes = VoiceCommandParser.parse('iya');
    expect(yes.type, VoiceIntent.sosConfirm);
    expect(yes.data['confirm'], isTrue);

    final no = VoiceCommandParser.parse('tidak');
    expect(no.data['confirm'], isFalse);
  });

  test('"saya" does not trigger confirmation', () {
    expect(VoiceCommandParser.parse('rute saya').type, VoiceIntent.routes);
    expect(VoiceCommandParser.parse('status bantuan saya').type, VoiceIntent.status);
    expect(VoiceCommandParser.parse('saya mau minta bantuan').type, VoiceIntent.sos);
  });

  test('unrecognized -> none', () {
    expect(VoiceCommandParser.parse('xyz asdf').type, VoiceIntent.none);
  });
}
