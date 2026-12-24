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
  'petrol_pso_listed': 'PSO Petrol',
  'hsd_pso_listed': 'PSO Diesel',
};

const dailyUtilityUnits = <String, String>{
  'petrol_ex_depot': 'Rs/L',
  'hsd_ex_depot': 'Rs/L',
  'lpg_consumer_kg': 'Rs/kg',
  'lpg_consumer_cylinder': 'Rs/11.8 kg cylinder',
  'pollen_islamabad': 'grains/m³',
  'petrol_pso_listed': 'Rs/L',
  'hsd_pso_listed': 'Rs/L',
};

String pakistanDay(DateTime now) =>
    now.toUtc().add(const Duration(hours: 5)).toIso8601String().substring(0, 10);

class DailyReading {
  final String key, effectiveOn, validThrough, sourceName, sourceUrl, verifiedAtUtc;
  final String? station;
  final num value;
  final bool visible;
  final bool allowsAutomaticUpdates;

  const DailyReading({required this.key, required this.value, required this.effectiveOn,
    required this.validThrough, required this.sourceName, required this.sourceUrl,
    required this.station, required this.verifiedAtUtc, required this.visible,
    this.allowsAutomaticUpdates = false});

  factory DailyReading.fromJson(Map<String, dynamic> json) => DailyReading(
    key: json['key'] as String, value: json['value'] as num,
    effectiveOn: json['effectiveOn'] as String, validThrough: json['validThrough'] as String,
    sourceName: json['sourceName'] as String, sourceUrl: json['sourceUrl'] as String,
    station: json['station'] as String?, verifiedAtUtc: json['verifiedAtUtc'] as String,
    visible: json['visible'] == true,
    allowsAutomaticUpdates: json['allowsAutomaticUpdates'] == true,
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
  Future<void> allowAutomatic(String key) async {
    await _client.post('/api/daily-utilities/admin/$key/allow-automatic', auth: true, body: <String,dynamic>{});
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
  Timer? _motionTimer;
  final ScrollController _scroll = ScrollController();
  bool _paused = false;
  bool _reverse = false;
  bool _foreground = true;
  bool _autoMoving = false;

  bool get _canMove => mounted && widget.isActive && _foreground &&
      !_paused && !MediaQuery.disableAnimationsOf(context) &&
      !MediaQuery.accessibleNavigationOf(context);

  void _stopMotion() {
    if (_scroll.hasClients && _autoMoving) {
      _scroll.jumpTo(_scroll.offset);
    }
  }

  Future<void> _move() async {
    if (!_canMove || !_scroll.hasClients || _autoMoving ||
        _scroll.position.isScrollingNotifier.value) return;
    final max = _scroll.position.maxScrollExtent;
    if (max <= 1) return;
    final from = _scroll.offset;
    if (from >= max - 1) _reverse = true;
    if (from <= 1) _reverse = false;
    final target = _reverse ? 0.0 : max;
    final ms = ((target - from).abs() / 28 * 1000).round();
    if (ms <= 0) return;
    _autoMoving = true;
    try {
      await _scroll.animateTo(target, duration: Duration(milliseconds: ms),
          curve: Curves.linear);
    } finally {
      _autoMoving = false;
    }
  }
  bool _loading = false;
  int _ticks = 0;
  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? DailyUtilitiesRepository();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isActive) _load();
    _motionTimer = Timer.periodic(const Duration(seconds: 3), (_) => _move());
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
    if (!widget.isActive) _stopMotion();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && widget.isActive) {
      _load();
    } else {
      _stopMotion();
    }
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
    _motionTimer?.cancel();
    _scroll.dispose();
    if (widget.repository == null) _repository.dispose();
    super.dispose();
  }

  void _details(DailyReading reading) {
    if (!_paused) setState(() => _paused = true);
    _stopMotion();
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
          if (reading.key.endsWith('_pso_listed')) const Text('PSO’s own published price, excluding freight. Not a government cap or a local pump quote.'),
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
    final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: const Color(0xFFF0F8F5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: Color(0xFFCEE6DB)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(children: [
          const Padding(
            padding: EdgeInsets.only(left: 10, right: 4),
            child: Tooltip(
              message: 'Daily rates and readings',
              child: Icon(Icons.trending_up_rounded,
                  size: 18, color: Color(0xFF23634D)),
            ),
          ),
          Expanded(
            child: Listener(
              onPointerDown: (_) {
                if (!_paused && !reduceMotion) {
                  setState(() => _paused = true);
                  _stopMotion();
                }
              },
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0)
                      const Text('•', style: TextStyle(color: Color(0xFF86AA99))),
                    InkWell(
                      onTap: () => _details(rows[i]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                        child: Row(children: [
                          Text('${rows[i].label}: ',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF23634D))),
                          Text(rows[i].displayValue,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800,
                              color: Color(0xFF174B38))),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ),
          if (!reduceMotion)
            IconButton(
              tooltip: _paused ? 'Resume ticker' : 'Pause ticker',
              onPressed: () {
                setState(() => _paused = !_paused);
                if (_paused) _stopMotion();
              },
              icon: Icon(_paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  size: 18, color: const Color(0xFF23634D)),
            ),
        ]),
      ),
    );
  }
}
