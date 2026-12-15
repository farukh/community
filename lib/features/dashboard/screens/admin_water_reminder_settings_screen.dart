import 'package:flutter/material.dart';

import '../../../data/models/water_reminder_settings.dart';
import '../../../data/repositories/water_supply_repository.dart';
import '../../../shared/widgets/async_state_views.dart';
import '../admin_common.dart';

class AdminWaterReminderSettingsScreen extends StatefulWidget {
  const AdminWaterReminderSettingsScreen({super.key, required this.repository});

  final WaterSupplyRepository repository;

  @override
  State<AdminWaterReminderSettingsScreen> createState() =>
      _AdminWaterReminderSettingsScreenState();
}

enum _ReminderKind { before, supplyDay, noDefaultBlock }

class _AdminWaterReminderSettingsScreenState
    extends State<AdminWaterReminderSettingsScreen> {
  final _form = GlobalKey<FormState>();
  final _beforeText = TextEditingController();
  final _dayText = TextEditingController();
  final _noDefaultBlockText = TextEditingController();

  WaterReminderSettings? _loaded;
  String? _loadError;
  late TimeOfDay _beforeTime;
  late TimeOfDay _dayTime;
  late TimeOfDay _noDefaultBlockTime;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _beforeText.dispose();
    _dayText.dispose();
    _noDefaultBlockText.dispose();
    super.dispose();
  }

  static TimeOfDay _time(int minutes) =>
      TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);

  static int _minutes(TimeOfDay time) => time.hour * 60 + time.minute;

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final settings = await widget.repository.fetchReminderSettings();
      if (!mounted) return;
      setState(() {
        _loaded = settings;
        _beforeTime = _time(settings.dayBeforeMinutes);
        _dayTime = _time(settings.supplyDayMinutes);
        _beforeText.text = settings.dayBeforeMessage;
        _dayText.text = settings.supplyDayMessage;
        _noDefaultBlockTime = _time(settings.noDefaultBlockMinutes);
        _noDefaultBlockText.text = settings.noDefaultBlockMessage;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _loadError = 'Could not load reminder settings.');
      }
    }
  }

  Future<void> _chooseTime(_ReminderKind kind) async {
    final selected = await showTimePicker(
      context: context,
      initialTime: switch (kind) {
        _ReminderKind.before => _beforeTime,
        _ReminderKind.supplyDay => _dayTime,
        _ReminderKind.noDefaultBlock => _noDefaultBlockTime,
      },
    );
    if (selected == null || !mounted) return;
    setState(() {
      switch (kind) {
        case _ReminderKind.before:
          _beforeTime = selected;
        case _ReminderKind.supplyDay:
          _dayTime = selected;
        case _ReminderKind.noDefaultBlock:
          _noDefaultBlockTime = selected;
      }
    });
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final settings = WaterReminderSettings(
      dayBeforeMinutes: _minutes(_beforeTime),
      dayBeforeMessage: _beforeText.text.trim(),
      supplyDayMinutes: _minutes(_dayTime),
      supplyDayMessage: _dayText.text.trim(),
      noDefaultBlockMinutes: _minutes(_noDefaultBlockTime),
      noDefaultBlockMessage: _noDefaultBlockText.text.trim(),
    );
    setState(() => _saving = true);
    try {
      await widget.repository.saveReminderSettings(settings);
      if (!mounted) return;
      setState(() => _loaded = settings);
      showAdminSuccess(context, 'Water reminder settings saved.');
    } catch (error) {
      if (mounted) handleAdminError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _editor({
    required String label,
    required _ReminderKind kind,
    required TimeOfDay time,
    required TextEditingController controller,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleMedium),
      OutlinedButton.icon(
        onPressed: _saving ? null : () => _chooseTime(kind),
        icon: const Icon(Icons.schedule),
        label: Text(time.format(context)),
      ),
      const SizedBox(height: 8),
      TextFormField(
        controller: controller,
        enabled: !_saving,
        decoration: const InputDecoration(
          labelText: 'Message',
          border: OutlineInputBorder(),
        ),
        minLines: 2,
        maxLines: 4,
        maxLength: WaterReminderSettings.maxMessageLength,
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
            return 'Enter a reminder message.';
          }
          if (kind == _ReminderKind.noDefaultBlock &&
              value.toLowerCase().contains('{block}')) {
            return 'Leave out {block} for this reminder.';
          }
          return null;
        },
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Water reminders')),
      body: SafeArea(
        child: _loadError != null
            ? ErrorStateView(message: _loadError!, onRetry: _load)
            : _loaded == null
            ? const LoadingStateView()
            : Form(
                key: _form,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Times follow each phone’s local clock. '
                        'The app uses the new settings after it opens and syncs.',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Use {block} in the first two reminders to include the resident’s saved block name.',
                      ),
                      const SizedBox(height: 24),
                      _editor(
                        label: 'Day before supply',
                        kind: _ReminderKind.before,
                        time: _beforeTime,
                        controller: _beforeText,
                      ),
                      const SizedBox(height: 16),
                      _editor(
                        label: 'On supply day',
                        kind: _ReminderKind.supplyDay,
                        time: _dayTime,
                        controller: _dayText,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Residents who haven’t saved a block receive this reminder every other day.',
                      ),
                      const SizedBox(height: 8),
                      _editor(
                        label: 'No default block',
                        kind: _ReminderKind.noDefaultBlock,
                        time: _noDefaultBlockTime,
                        controller: _noDefaultBlockText,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(
                          _saving ? 'Saving…' : 'Save reminder settings',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    ),
  );
}
