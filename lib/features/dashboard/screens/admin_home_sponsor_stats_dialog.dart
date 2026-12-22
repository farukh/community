import 'package:flutter/material.dart';

import '../../../data/repositories/promotions_repository.dart';

class AdminHomeSponsorStatsDialog extends StatefulWidget {
  const AdminHomeSponsorStatsDialog({
    super.key,
    required this.repository,
    required this.bookingId,
    required this.business,
    required this.bookingStart,
    required this.bookingEnd,
    this.todayOverride,
  });

  final PromotionsRepository repository;
  final int bookingId;
  final String business;
  final DateTime bookingStart;
  final DateTime bookingEnd;
  final DateTime? todayOverride;

  @override
  State<AdminHomeSponsorStatsDialog> createState() =>
      _AdminHomeSponsorStatsDialogState();
}

class _AdminHomeSponsorStatsDialogState
    extends State<AdminHomeSponsorStatsDialog> {
  late final DateTime _today = widget.todayOverride ?? _pakistanToday();
  late DateTimeRange? _range = _defaultRange();
  late Future<Map<String, dynamic>>? _stats = _range == null ? null : _load();

  DateTimeRange? _defaultRange() {
    final start = DateUtils.dateOnly(widget.bookingStart);
    final end = DateUtils.dateOnly(widget.bookingEnd);
    if (start.isAfter(_today) || end.isBefore(start)) return null;
    final through = end.isBefore(_today) ? end : _today;
    final windowFloor = DateTime(
      through.year,
      through.month,
      through.day - 365,
    );
    return DateTimeRange(
      start: start.isBefore(windowFloor) ? windowFloor : start,
      end: through,
    );
  }

  static DateTime _pakistanToday() {
    final parts = DateTime.now().toUtc().add(const Duration(hours: 5));
    return DateTime(parts.year, parts.month, parts.day);
  }

  static String _date(DateTime date) => date.toIso8601String().split('T').first;

  Future<Map<String, dynamic>> _load() => widget.repository.homeStats(
    widget.bookingId,
    _date(_range!.start),
    _date(_range!.end),
  );

  Future<void> _dates() async {
    final selected = await showDateRangePicker(
      context: context,
      initialDateRange: _range,
      currentDate: _today,
      firstDate:
          widget.bookingStart.isBefore(
            DateTime(_today.year, _today.month, _today.day - 365),
          )
          ? DateUtils.dateOnly(widget.bookingStart)
          : DateTime(_today.year, _today.month, _today.day - 365),
      lastDate: _today,
    );
    if (!mounted || selected == null) return;
    final days =
        DateTime.utc(selected.end.year, selected.end.month, selected.end.day)
            .difference(
              DateTime.utc(
                selected.start.year,
                selected.start.month,
                selected.start.day,
              ),
            )
            .inDays;
    if (days > 365) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a range of up to 366 days.')),
      );
      return;
    }
    setState(() {
      _range = selected;
      _stats = _load();
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Home sponsor stats · ${widget.business}'),
    scrollable: true,
    content: SizedBox(
      width: 400,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Campaign: ${_date(widget.bookingStart)} to ${_date(widget.bookingEnd)} (PKT)',
          ),
          const SizedBox(height: 8),
          if (_range == null)
            const Text(
              'This campaign has not started. Stats will be available once it begins.',
            ),
          if (_range != null) ...[
            Text(
              'Report: ${_date(_range!.start)} to ${_date(_range!.end)} (PKT)',
            ),
            TextButton.icon(
              onPressed: _dates,
              icon: const Icon(Icons.date_range),
              label: const Text('Change dates'),
            ),
            FutureBuilder<Map<String, dynamic>>(
              future: _stats,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError || !snapshot.hasData) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Could not load stats.'),
                      TextButton(
                        onPressed: () => setState(() => _stats = _load()),
                        child: const Text('Retry'),
                      ),
                    ],
                  );
                }
                final values = snapshot.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ad views: ${values['impressions']}'),
                    Text('Call button taps: ${values['callTaps']}'),
                    Text('WhatsApp button taps: ${values['whatsAppTaps']}'),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Counts only supported online apps and web visits since tracking began. '
            'Views are not unique people; taps do not confirm calls or messages. '
            'Featured listings are not included.',
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
    ],
  );
}
