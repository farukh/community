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

  testWidgets('PSO supplier reading is explicitly labeled and not a government quote', (tester) async {
    final day = pakistanDay(DateTime.now());
    final repo = _StubUtilities([
      DailyReading(key: 'petrol_pso_listed', value: 303, effectiveOn: day,
        validThrough: day, sourceName: 'PSO (published rates excluding freight)',
        sourceUrl: 'https://psopk.com/en/fuels/fuel-prices', station: null,
        verifiedAtUtc: DateTime.now().toUtc().toIso8601String(), visible: true),
    ]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DailyUtilitiesTicker(repository: repo))));
    await tester.pump();
    expect(find.text('PSO Petrol: '), findsOneWidget);
    expect(find.text('303 Rs/L'), findsOneWidget);
    await tester.tap(find.text('303 Rs/L'));
    await tester.pumpAndSettle();
    expect(find.text('Source: PSO (published rates excluding freight)'), findsOneWidget);
    expect(find.textContaining('Not a government cap'), findsOneWidget);
    expect(find.text('Ex-depot rate, not a local pump quote.'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });

  testWidgets('ticker scrolls gently, pauses and respects reduced motion', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final day = pakistanDay(DateTime.now());
    final repo = _StubUtilities([
      for (final key in ['petrol_ex_depot', 'hsd_ex_depot', 'lpg_consumer_cylinder'])
        DailyReading(key: key, value: 302, effectiveOn: day,
          validThrough: day, sourceName: 'OGRA', sourceUrl: 'https://www.ogra.org.pk',
          station: null, verifiedAtUtc: DateTime.now().toUtc().toIso8601String(), visible: true),
    ]);
    Widget app(bool reduced) => MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
      home: Scaffold(body: DailyUtilitiesTicker(repository: repo)),
    );
    await tester.pumpWidget(app(false));
    await tester.pump();
    final scroll = tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView)).controller!;
    expect(scroll.offset, 0);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(scroll.offset, closeTo(28, 2));
    await tester.tap(find.byTooltip('Pause ticker'));
    await tester.pump();
    final pausedAt = scroll.offset;
    await tester.pump(const Duration(seconds: 6));
    expect(scroll.offset, pausedAt);
    expect(find.byTooltip('Resume ticker'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app(true));
    await tester.pump();
    final reducedScroll = tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView)).controller!;
    await tester.pump(const Duration(seconds: 6));
    expect(reducedScroll.offset, 0);
    expect(find.byTooltip('Pause ticker'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });
}
