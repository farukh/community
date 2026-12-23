import 'package:community/features/daily_utilities/daily_utilities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

class _StubUtilities extends DailyUtilitiesRepository {
  _StubUtilities(this.rows);
  final List<DailyReading> rows;
  @override
  Future<List<DailyReading>> read({bool admin = false}) async => rows;
}

void main() {
  test('PKT midnight expires daily readings, unknown or hidden data stays off Home', () {
    const reading = DailyReading(key: 'petrol_ex_depot', value: 302, effectiveOn: '2026-12-23',
      validThrough: '2026-12-23', sourceName: 'OGRA', sourceUrl: 'https://www.ogra.org.pk',
      station: null, verifiedAtUtc: '2026-12-23T05:00:00Z', visible: true);
    expect(reading.currentAt(DateTime.utc(2026, 12, 22, 18, 59)), false);
    expect(reading.currentAt(DateTime.utc(2026, 12, 22, 19)), true);
    expect(reading.currentAt(DateTime.utc(2026, 12, 23, 19)), false);
    expect(reading.displayValue, '302 Rs/L');
    expect(reading.label, contains('ex-depot'));
    expect(dailyUtilityLabels.containsKey('lpg_producer'), false);
  });
  testWidgets('current reading shows value and source, expired data absent', (tester) async {
    final day = pakistanDay(DateTime.now());
    final repo = _StubUtilities([
      DailyReading(key: 'petrol_ex_depot', value: 302, effectiveOn: day,
        validThrough: day, sourceName: 'OGRA', sourceUrl: 'https://www.ogra.org.pk',
        station: null, verifiedAtUtc: DateTime.now().toUtc().toIso8601String(), visible: true),
      const DailyReading(key: 'lpg_consumer_kg', value: 20, effectiveOn: '2000-01-01',
        validThrough: '2000-01-01', sourceName: 'Test', sourceUrl: 'https://www.ogra.org.pk',
        station: null, verifiedAtUtc: '2000-01-01T00:00:00Z', visible: true),
    ]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DailyUtilitiesTicker(repository: repo))));
    await tester.pump();
    expect(find.text('302 Rs/L'), findsOneWidget);
    expect(find.text('20 Rs/kg'), findsNothing);
    await tester.tap(find.text('302 Rs/L'));
    await tester.pumpAndSettle();
    expect(find.text('Source: OGRA'), findsOneWidget);
    expect(find.text('Ex-depot rate, not a local pump quote.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });
}
