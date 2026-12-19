import '../models/gym_schedule_model.dart';
import '../services/water_schedule_api.dart';
import '../models/water_schedule_model.dart';
class CommunityRepository {
  /// Loads the weekly water timetable stored in CommunityDb.
  static Future<List<WaterScheduleItem>> loadWaterSchedule() async {
    final api = WaterScheduleApi();
    try {
      return await api.getSchedule();
    } finally {
      api.dispose();
    }
  }

  /// Calculates the 7 dates of the current week from Monday to Sunday (matching React Native gymTiming.jsx)
  static List<GymDayItem> getCurrentWeekDates([DateTime? testDate]) {
    final now = testDate ?? DateTime.now();
    // Monday is weekday 1, Sunday is weekday 7
    final currentWeekday = now.weekday; // 1 = Mon, ..., 7 = Sun
    final monday = now.subtract(Duration(days: currentWeekday - 1));

    const dayNames = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    final List<GymDayItem> items = [];

    for (int i = 0; i < 7; i++) {
      final dayDate = monday.add(Duration(days: i));
      final isToday = dayDate.year == now.year &&
          dayDate.month == now.month &&
          dayDate.day == now.day;
      items.add(GymDayItem(
        dayName: dayNames[i],
        date: dayDate.day,
        isToday: isToday,
      ));
    }

    return items;
  }
}
