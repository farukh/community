import 'package:community/features/daily_utilities/daily_utilities.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
