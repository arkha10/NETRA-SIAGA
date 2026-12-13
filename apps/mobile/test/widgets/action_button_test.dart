import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netra_siaga_mobile/shared/widgets/action_button.dart';

void main() {
  testWidgets('PrimaryActionButton exposes semantics label and fires on tap',
      (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrimaryActionButton(
            label: 'Minta Bantuan',
            hint: 'Kirim permintaan bantuan.',
            onPressed: () => tapped = true,
          ),
        ),
      ),
    );

    final semantics = tester.getSemantics(find.byType(PrimaryActionButton));
    expect(semantics.label, contains('Minta Bantuan'));

    await tester.tap(find.byType(PrimaryActionButton));
    expect(tapped, isTrue);
  });

  testWidgets('PrimaryActionButton disabled while loading', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrimaryActionButton(
            label: 'Kirim',
            loading: true,
            onPressed: () => tapped = true,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(PrimaryActionButton), warnIfMissed: false);
    expect(tapped, isFalse);
  });
}
