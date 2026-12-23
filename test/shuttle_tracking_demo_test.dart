import 'package:community/features/shuttle/shuttle_tracking_demo_source.dart';
import 'package:community/features/shuttle/shuttle_tracking_demo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final beginning = DateTime.utc(2026);
  test('simulation starts stopped, moves in 10-second samples, and clears', () {
    final source = ShuttleDemoSource();
    expect(source.snapshot(beginning).signal, ShuttleSignal.stopped);
    source.start(beginning);
    expect(source.snapshot(beginning).position, 0);
    expect(source.snapshot(beginning.add(const Duration(seconds: 9))).position, 0);
    expect(source.snapshot(beginning.add(const Duration(seconds: 10))).position, 0.1);
    source.stop();
    final stopped = source.snapshot(beginning);
    expect(stopped.signal, ShuttleSignal.stopped);
    expect(stopped.position, isNull);
    expect(stopped.lastUpdate, isNull);
  });

  test('weak signal freezes, stale at 30s, pin expires after 60s, restores', () {
    final source = ShuttleDemoSource()..start(beginning);
    final last = beginning.add(const Duration(seconds: 10));
    source.loseSignal(last);
    final at29 = source.snapshot(last.add(const Duration(seconds: 29)));
    expect(at29.signal, ShuttleSignal.fresh);
    expect(at29.position, 0.1);
    final at30 = source.snapshot(last.add(const Duration(seconds: 30)));
    expect(at30.signal, ShuttleSignal.stale);
    expect(at30.position, 0.1);
    final at60 = source.snapshot(last.add(const Duration(seconds: 60)));
    expect(at60.signal, ShuttleSignal.expired);
    expect(at60.position, isNull);
    source.restoreSignal(last.add(const Duration(seconds: 60)));
    expect(source.snapshot(last.add(const Duration(seconds: 60))).signal, ShuttleSignal.fresh);
  });

  testWidgets('actual demo widget is present only in explicitly staging builds', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: ShuttleTrackingDemo())),
    ));
    const staging = String.fromEnvironment('NEIGHBORHUB_ENV') == 'staging';
    expect(shuttleTrackingDemoEnabled, staging);
    if (!staging) {
      expect(find.text('Shuttle tracking demo'), findsNothing);
      expect(find.text('Simulation only · Not live'), findsNothing);
      return;
    }
    await tester.tap(find.text('Shuttle tracking demo'));
    await tester.pumpAndSettle();
    expect(find.text('Simulation only · Not live'), findsOneWidget);
    await tester.tap(find.text('Operator demo'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start demo'));
    await tester.tap(find.text('Start demo'));
    await tester.pump();
    expect(find.byKey(const ValueKey('demo-shuttle-pin')), findsOneWidget);
    await tester.ensureVisible(find.text('Simulate weak signal'));
    await tester.tap(find.text('Simulate weak signal'));
    await tester.pump();
    expect(find.textContaining('Weak signal · Last seen'), findsOneWidget);
    await tester.ensureVisible(find.text('Advance demo 30s'));
    await tester.tap(find.text('Advance demo 30s'));
    await tester.pump();
    expect(find.text('Signal lost · No current position'), findsOneWidget);
    expect(find.byKey(const ValueKey('demo-shuttle-pin')), findsNothing);
    await tester.ensureVisible(find.text('Restore signal'));
    await tester.tap(find.text('Restore signal'));
    await tester.pump();
    expect(find.byKey(const ValueKey('demo-shuttle-pin')), findsOneWidget);
    await tester.ensureVisible(find.text('Stop demo'));
    await tester.tap(find.text('Stop demo'));
    await tester.pump();
    expect(find.byKey(const ValueKey('demo-shuttle-pin')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
