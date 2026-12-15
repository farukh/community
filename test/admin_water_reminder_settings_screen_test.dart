import 'package:community/data/models/water_reminder_settings.dart';
import 'package:community/data/repositories/water_supply_repository.dart';
import 'package:community/features/dashboard/screens/admin_water_reminder_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ReminderRepository extends WaterSupplyRepository {
  WaterReminderSettings? saved;

  @override
  Future<WaterReminderSettings> fetchReminderSettings() async =>
      WaterReminderSettings.defaults;

  @override
  Future<void> saveReminderSettings(WaterReminderSettings settings) async {
    saved = settings;
  }
}

void main() {
  testWidgets('admin can edit and save the no-default-block reminder', (
    tester,
  ) async {
    final repository = _ReminderRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: AdminWaterReminderSettingsScreen(repository: repository),
      ),
    );
    await tester.pumpAndSettle();

    final editor = find.byType(TextFormField).at(2);
    final save = find.text('Save reminder settings');
    await tester.scrollUntilVisible(
      editor,
      250,
      scrollable: find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('No default block'), findsOneWidget);
    await tester.enterText(
      editor,
      'Check the calendar before running the motor.',
    );
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(repository.saved?.noDefaultBlockMinutes, 600);
    expect(
      repository.saved?.noDefaultBlockMessage,
      'Check the calendar before running the motor.',
    );
    expect(repository.saved?.dayBeforeMinutes, 1200);
    expect(repository.saved?.supplyDayMinutes, 420);
  });
}
