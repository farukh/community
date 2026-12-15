import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/features/community_services/contact_actions.dart';

void main() {
  test('accepts local and international phone formats and service numbers', () {
    expect(phoneCallUri(' 051-1234567 ').toString(), 'tel:0511234567');
    expect(phoneCallUri('+92 (300) 123-4567').toString(), 'tel:+923001234567');
    expect(phoneCallUri('1122').toString(), 'tel:1122');
  });

  test('rejects placeholders and unsafe dial strings', () {
    for (final number in [null, 'soon', '()', '123+456', '123;456', '*123#']) {
      expect(phoneCallUri(number), isNull);
    }
  });

  testWidgets('only shows a labelled call action for a valid number', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              CallContactButton(
                number: '1122',
                label: 'Call Emergency',
                prominent: true,
              ),
              CallContactButton(number: null, label: 'Call Reception'),
            ],
          ),
        ),
      ),
    );
    expect(
      find.widgetWithText(FilledButton, 'Call Emergency: 1122'),
      findsOneWidget,
    );
    expect(find.textContaining('Call Reception'), findsNothing);
  });
}
