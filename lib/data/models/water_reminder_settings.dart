class WaterReminderSettings {
  const WaterReminderSettings({
    required this.dayBeforeMinutes,
    required this.dayBeforeMessage,
    required this.supplyDayMinutes,
    required this.supplyDayMessage,
    this.noDefaultBlockMinutes = defaultNoDefaultBlockMinutes,
    this.noDefaultBlockMessage = defaultNoDefaultBlockMessage,
  });

  static const int defaultNoDefaultBlockMinutes = 10 * 60;
  static const String defaultNoDefaultBlockMessage =
      'Water supply kab ani hay? Check in App…';
  static const int maxMessageLength = 180;
  static const defaults = WaterReminderSettings(
    dayBeforeMinutes: 20 * 60,
    dayBeforeMessage: 'Pani kal supply hona hai ({block}). Motor chalani hai? Apne sector ka schedule check karein.',
    supplyDayMinutes: 7 * 60,
    supplyDayMessage: 'Aaj aapke sector ({block}) mein pani ki supply hai. Check karein ke supply aa gayi hai ya nahi.',
  );

  final int dayBeforeMinutes;
  final String dayBeforeMessage;
  final int supplyDayMinutes;
  final String supplyDayMessage;
  final int noDefaultBlockMinutes;
  final String noDefaultBlockMessage;

  factory WaterReminderSettings.fromJson(Map<String, dynamic> json) {
    int minutes(String key) {
      final value = json[key];
      if (value is! int || value < 0 || value >= 1440) {
        throw const FormatException('Invalid reminder time.');
      }
      return value;
    }

    String message(String key) {
      final value = json[key];
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > maxMessageLength) {
        throw const FormatException('Invalid reminder message.');
      }
      return value.trim();
    }

    final hasNoDefaultBlockSettings =
        json.containsKey('noDefaultBlockMinutes') ||
        json.containsKey('noDefaultBlockMessage');
    final noDefaultBlockMessage = hasNoDefaultBlockSettings
        ? message('noDefaultBlockMessage')
        : defaultNoDefaultBlockMessage;
    if (noDefaultBlockMessage.toLowerCase().contains('{block}')) {
      throw const FormatException('Invalid no-default-block reminder message.');
    }

    return WaterReminderSettings(
      dayBeforeMinutes: minutes('dayBeforeMinutes'),
      dayBeforeMessage: message('dayBeforeMessage'),
      supplyDayMinutes: minutes('supplyDayMinutes'),
      supplyDayMessage: message('supplyDayMessage'),
      noDefaultBlockMinutes: hasNoDefaultBlockSettings
          ? minutes('noDefaultBlockMinutes')
          : defaultNoDefaultBlockMinutes,
      noDefaultBlockMessage: noDefaultBlockMessage,
    );
  }

  Map<String, dynamic> toJson() => {
    'dayBeforeMinutes': dayBeforeMinutes,
    'dayBeforeMessage': dayBeforeMessage,
    'supplyDayMinutes': supplyDayMinutes,
    'supplyDayMessage': supplyDayMessage,
    'noDefaultBlockMinutes': noDefaultBlockMinutes,
    'noDefaultBlockMessage': noDefaultBlockMessage,
  };
}
