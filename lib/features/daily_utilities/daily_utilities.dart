import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/network/api_client.dart';

const dailyUtilityLabels = <String, String>{
  'petrol_ex_depot': 'Petrol (ex-depot)',
  'hsd_ex_depot': 'Diesel (HSD, ex-depot)',
  'lpg_consumer_kg': 'LPG (consumer)',
  'lpg_consumer_cylinder': 'LPG (consumer)',
  'pollen_islamabad': 'Islamabad pollen',
};

const dailyUtilityUnits = <String, String>{
  'petrol_ex_depot': 'Rs/L',
  'hsd_ex_depot': 'Rs/L',
  'lpg_consumer_kg': 'Rs/kg',
  'lpg_consumer_cylinder': 'Rs/11.8 kg cylinder',
  'pollen_islamabad': 'grains/m³',
};

String pakistanDay(DateTime now) =>
    now.toUtc().add(const Duration(hours: 5)).toIso8601String().substring(0, 10);

class DailyReading {
  final String key, effectiveOn, validThrough, sourceName, sourceUrl, verifiedAtUtc;
  final String? station;
  final num value;
  final bool visible;

  const DailyReading({required this.key, required this.value, required this.effectiveOn,
    required this.validThrough, required this.sourceName, required this.sourceUrl,
    required this.station, required this.verifiedAtUtc, required this.visible});

  factory DailyReading.fromJson(Map<String, dynamic> json) => DailyReading(
    key: json['key'] as String, value: json['value'] as num,
    effectiveOn: json['effectiveOn'] as String, validThrough: json['validThrough'] as String,
    sourceName: json['sourceName'] as String, sourceUrl: json['sourceUrl'] as String,
    station: json['station'] as String?, verifiedAtUtc: json['verifiedAtUtc'] as String,
    visible: json['visible'] == true,
  );

  bool currentAt(DateTime now) {
    final day = pakistanDay(now);
    return visible && dailyUtilityLabels.containsKey(key) &&
      effectiveOn.compareTo(day) <= 0 && validThrough.compareTo(day) >= 0;
  }

  String get verifiedDate {
    final raw = verifiedAtUtc;
    final date = DateTime.tryParse(raw.endsWith('Z') ? raw : '${raw}Z');
    return date == null ? 'Unknown' : pakistanDay(date);
  }
  String get label => dailyUtilityLabels[key] ?? key;
  String get displayValue => '${value.toStringAsFixed(value == value.round() ? 0 : 2)} ${dailyUtilityUnits[key] ?? ''}';
}

class DailyUtilitiesRepository {
  DailyUtilitiesRepository({ApiClient? client}) : _client = client ?? ApiClient();
  final ApiClient _client;
  Future<List<DailyReading>> read({bool admin = false}) async {
    final json = await _client.get('/api/daily-utilities${admin ? '/admin' : ''}', auth: admin);
    return (json as List).map((e) => DailyReading.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }
  Future<void> save(String key, Map<String, dynamic> data) async {
    await _client.put('/api/daily-utilities/admin/$key', body: data, auth: true);
  }
  void dispose() => _client.dispose();
}

class DailyUtilitiesTicker extends StatefulWidget {
  const DailyUtilitiesTicker({super.key, this.repository, this.isActive = true});
  final DailyUtilitiesRepository? repository;
  final bool isActive;

  @override
  State<DailyUtilitiesTicker> createState() => _DailyUtilitiesTickerState();
}

class _DailyUtilitiesTickerState extends State<DailyUtilitiesTicker> with WidgetsBindingObserver {
  late final DailyUtilitiesRepository _repository;
  List<DailyReading> _readings = [];
  Timer? _timer;
  bool _loading = false;
  int _ticks = 0;
  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? DailyUtilitiesRepository();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isActive) _load();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted || !widget.isActive) return;
      setState(() {}); // Remove readings after Pakistan midnight, even without connectivity.
      if (++_ticks % 5 == 0) _load();
    });
  }
  @override
  void didUpdateWidget(covariant DailyUtilitiesTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) _load();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.isActive) _load();
  }
  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final rows = await _repository.read();
      if (mounted) setState(() => _readings = rows);
    } catch (_) {
      // A missing optional endpoint or failed request must not obstruct Home.
      if (mounted) setState(() => _readings = []);
    } finally {
      _loading = false;
    }
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    if (widget.repository == null) _repository.dispose();
    super.dispose();
  }

  void _details(DailyReading reading) {
    showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: Text(reading.label),
      content: SingleChildScrollView(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(reading.displayValue, style: Theme.of(ctx).textTheme.headlineSmall),
          if (reading.station != null) Text('Station: ${reading.station}'),
          Text('Effective: ${reading.effectiveOn} (PKT)'),
          Text('Valid through: ${reading.validThrough} (PKT)'),
          Text('Last verified: ${reading.verifiedDate} (PKT)'),
          Text('Source: ${reading.sourceName}'),
          if (reading.key.endsWith('ex_depot')) const Text('Ex-depot rate, not a local pump quote.'),
          if (reading.key == 'pollen_islamabad') const Text('Station reading; not a DHA Valley measurement.'),
          TextButton(onPressed: () async {
            final uri = Uri.tryParse(reading.sourceUrl);
            if (uri != null && uri.scheme == 'https') await launchUrl(uri, mode: LaunchMode.externalApplication);
          }, child: const Text('View source')),
        ],
      )),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _readings.where((r) => r.currentAt(DateTime.now())).toList();
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xFFF0F8F5), borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFCEE6DB))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.fromLTRB(12, 9, 12, 2),
            child: Text('Daily rates & readings  •  Swipe for more', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF23634D)))),
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
            for (final r in rows)
              InkWell(onTap: () => _details(r), borderRadius: BorderRadius.circular(8),
                child: Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 10), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.label, style: const TextStyle(fontSize: 11, color: Color(0xFF23634D))),
                    Text(r.displayValue, style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF174B38))),
                    Text(r.station == null ? r.effectiveOn : '${r.station} · ${r.effectiveOn}',
                        style: const TextStyle(fontSize: 10, color: Color(0xFF23634D))),
                  ],
                ))),
          ]))
        ]),
      ),
    );
  }
}
