import 'package:flutter/material.dart';
import '../../daily_utilities/daily_utilities.dart';
import '../admin_common.dart';

class AdminDailyUtilitiesScreen extends StatefulWidget {
  const AdminDailyUtilitiesScreen({super.key});
  @override
  State<AdminDailyUtilitiesScreen> createState() => _AdminDailyUtilitiesScreenState();
}

class _AdminDailyUtilitiesScreenState extends State<AdminDailyUtilitiesScreen> {
  final _repository = DailyUtilitiesRepository();
  Map<String, DailyReading> _readings = {};
  bool _loading = true;
  bool _failed = false;
  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _repository.dispose(); super.dispose(); }
  Future<void> _load() async {
    setState(() { _loading = true; _failed = false; });
    try {
      final rows = await _repository.read(admin: true);
      if (mounted) setState(() => _readings = {for (final row in rows) row.key: row});
    } catch(e) {
      if (mounted) { setState(() => _failed = true); handleAdminError(context, e); }
    } finally { if (mounted) setState(() => _loading = false); }
  }
  Future<void> _edit(String key) async {
    final result = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _ReadingEditor(repository: _repository, readingKey: key, existing: _readings[key])));
    if (result == true && mounted) _load();
  }

  Future<void> _allowAutomatic(String key) async {
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Allow automatic updates?'),
      content: const Text('Your current reading stays unchanged until the next verified source update. Saving a manual reading again restores the override.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Allow'))],
    ));
    if (confirmed != true || !mounted) return;
    setState(() => _loading = true);
    try {
      await _repository.allowAutomatic(key);
      if (mounted) { showAdminSuccess(context, 'Automatic updates allowed'); await _load(); }
    } catch (e) {
      if (mounted) { handleAdminError(context, e); setState(() => _loading = false); }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: buildAdminAppBar('Daily Utilities', onRefresh: _loading ? null : _load),
    backgroundColor: adminBackground,
    body: _loading ? const Center(child: CircularProgressIndicator()) :
      _failed ? Center(child: FilledButton(onPressed: _load, child: const Text('Retry'))) :
      Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 700),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const AdminHeaderCard(icon: Icons.local_gas_station_outlined, title: 'Daily rates & readings',
          subtitle: 'Enter verified rates from the stated source. PSO entries exclude freight and are not government prices. LPG must be a consumer rate, not producer price. Pollen must be an Islamabad station reading. Expired or hidden records never appear on Home.'),
        for (final key in dailyUtilityLabels.keys.where((key) => !key.endsWith('_pso_listed') || const String.fromEnvironment('NEIGHBORHUB_ENV') == 'staging'))
          Card(child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text('${dailyUtilityLabels[key]} • ${dailyUtilityUnits[key]}'),
            subtitle: Text(_readings[key] == null ? 'Not configured' :
              '${_readings[key]!.displayValue} · ${_readings[key]!.effectiveOn} to ${_readings[key]!.validThrough}\n${_readings[key]!.currentAt(DateTime.now()) ? "Visible" : "Hidden or expired"}'),
            trailing: const Icon(Icons.edit_outlined), onTap: () => _edit(key)),
            if (const String.fromEnvironment('NEIGHBORHUB_ENV') == 'staging' && _readings[key] != null)
              Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Row(children: [
                Expanded(child: Text(_readings[key]!.allowsAutomaticUpdates ? 'Automatic updates allowed' : 'Manual override until expiry')),
                if (!_readings[key]!.allowsAutomaticUpdates)
                  TextButton(onPressed: () => _allowAutomatic(key), child: const Text('Allow automatic')),
              ])),
          ])),
      ]))),
  );
}

class _ReadingEditor extends StatefulWidget {
  const _ReadingEditor({required this.repository, required this.readingKey, this.existing});
  final DailyUtilitiesRepository repository;
  final String readingKey;
  final DailyReading? existing;
  @override
  State<_ReadingEditor> createState() => _ReadingEditorState();
}

class _ReadingEditorState extends State<_ReadingEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _value, _effective, _through, _source, _url, _station;
  late bool _visible;
  bool _saving = false;
  bool get _pollen => widget.readingKey == 'pollen_islamabad';
  bool get _pso => widget.readingKey.endsWith('_pso_listed');
  @override
  void initState() {
    super.initState();
    final row = widget.existing;
    final now = pakistanDay(DateTime.now());
    _value = TextEditingController(text: row?.value.toString() ?? '');
    _effective = TextEditingController(text: row?.effectiveOn ?? now);
    _through = TextEditingController(text: row?.validThrough ?? now);
    _source = TextEditingController(text: row?.sourceName ?? (_pso ? 'PSO (published rates excluding freight)' : ''));
    _url = TextEditingController(text: row?.sourceUrl ?? (_pso ? 'https://psopk.com/en/fuels/fuel-prices' : ''));
    _station = TextEditingController(text: row?.station ?? '');
    _visible = row?.visible ?? false;
  }
  @override
  void dispose() {
    for (final controller in [_value, _effective, _through, _source, _url, _station]) { controller.dispose(); }
    super.dispose();
  }
  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.repository.save(widget.readingKey, {
        'value': num.parse(_value.text.trim()), 'effectiveOn': _effective.text,
        'validThrough': _through.text, 'sourceName': _source.text.trim(),
        'sourceUrl': _url.text.trim(), 'station': _pollen ? _station.text.trim() : null,
        'visible': _visible,
      });
      if (mounted) { showAdminSuccess(context, 'Verified reading saved'); Navigator.pop(context, true); }
    } catch (e) { if (mounted) handleAdminError(context, e); }
    finally { if (mounted) setState(() => _saving = false); }
  }
  Widget _field(TextEditingController c, String label, {int? max, TextInputType? type, String? Function(String?)? validate}) =>
    Padding(padding: const EdgeInsets.only(bottom: 12), child: TextFormField(
      controller: c, keyboardType: type, maxLength: max, enabled: !_saving,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      validator: validate ?? (s) => s == null || s.trim().isEmpty ? 'Required' : null,
    ));
  String? _date(String? s) {
    final value = s ?? '';
    return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) &&
      DateTime.tryParse(value)?.toIso8601String().substring(0, 10) == value ? null : 'Use YYYY-MM-DD';
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: buildAdminAppBar(dailyUtilityLabels[widget.readingKey]!),
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 660), child: Form(key: _form,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        _field(_value, 'Verified value (${dailyUtilityUnits[widget.readingKey]})',
          type: const TextInputType.numberWithOptions(decimal: true), validate: (s) {
            final v = num.tryParse(s?.trim() ?? '');
            return v == null || !v.isFinite || v < (_pollen ? 0 : .01) || v > 1000000 ? 'Enter a valid value' : null;
          }),
        _field(_effective, 'Effective date (PKT, YYYY-MM-DD)', validate: _date),
        _field(_through, 'Valid through (PKT, YYYY-MM-DD)', validate: _date),
        if (_pollen) _field(_station, 'Islamabad station (e.g. H-8)', max: 120),
        _field(_source, 'Official source name', max: 200),
        _field(_url, 'Source HTTPS URL', max: 1000, type: TextInputType.url),
        SwitchListTile(title: const Text('Show on Home'), subtitle: const Text('Only during the stated effective period.'),
          value: _visible, onChanged: _saving ? null : (v) => setState(() => _visible = v)),
        const Text('By saving, confirm the source, price type, date and unit. Last verified date is recorded automatically.'),
        const SizedBox(height: 12),
        AdminSaveButton(saving: _saving, label: 'Save reading', onPressed: _save),
      ])))),
  );
}
