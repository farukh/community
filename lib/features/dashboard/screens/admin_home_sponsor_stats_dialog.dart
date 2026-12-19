import 'package:flutter/material.dart';

import '../../../data/repositories/promotions_repository.dart';

class AdminHomeSponsorStatsDialog extends StatefulWidget {
  const AdminHomeSponsorStatsDialog({
    super.key,
    required this.repository,
    required this.bookingId,
    required this.business,
  });

  final PromotionsRepository repository;
  final int bookingId;
  final String business;

  @override
  State<AdminHomeSponsorStatsDialog> createState() =>
      _AdminHomeSponsorStatsDialogState();
}

class _AdminHomeSponsorStatsDialogState
    extends State<AdminHomeSponsorStatsDialog> {
  final DateTime _today = _pakistanToday();
  late DateTimeRange _range = DateTimeRange(
    start: DateTime(_today.year, _today.month, _today.day - 29),
    end: _today,
  );
  late Future<Map<String, dynamic>> _stats = _load();

  static DateTime _pakistanToday() {
    final parts = DateTime.now().toUtc().add(const Duration(hours: 5));
    return DateTime(parts.year, parts.month, parts.day);
  }

  static String _date(DateTime date) =>
      date.toIso8601String().split('T').first;

  Future<Map<String, dynamic>> _load() => widget.repository.homeStats(
    widget.bookingId,
    _date(_range.start),
    _date(_range.end),
  );

  Future<void> _dates() async {
    final selected = await showDateRangePicker(
      context: context,
      initialDateRange: _range,
      currentDate: _today,
      firstDate: DateTime(_today.year, _today.month, _today.day - 365),
      lastDate: _today,
    );
    if (!mounted || selected == null) return;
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
          Text('${_date(_range.start)} to ${_date(_range.end)} (PKT)'),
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
