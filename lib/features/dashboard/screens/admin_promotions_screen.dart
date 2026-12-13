import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../data/repositories/contacts_repository.dart';
import '../../../data/repositories/promotions_repository.dart';
import '../admin_common.dart';

class AdminPromotionsScreen extends StatefulWidget {
  const AdminPromotionsScreen({super.key});

  @override
  State<AdminPromotionsScreen> createState() => _AdminPromotionsScreenState();
}

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _today() {
  final now = DateTime.now().toUtc().add(const Duration(hours: 5));
  return DateTime(now.year, now.month, now.day);
}

String _pkr(Object? amount) => 'PKR ${(amount as num).toStringAsFixed(2)}';

String _paymentId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

const _labels = {1: 'Featured Listing', 2: 'Home Sponsor', 3: 'Both'};
const _packageNames = {
  'Featured': 'Featured Listing',
  'Home': 'Home Sponsor',
  'Both': 'Both',
};

class _AdminPromotionsScreenState extends State<AdminPromotionsScreen> {
  final _repo = PromotionsRepository();
  final _contactApi = ApiClient();
  late Future<List<Map<String, dynamic>>> _bookings = _repo.bookings();
  bool _busy = false;

  @override
  void dispose() {
    _repo.dispose();
    _contactApi.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (!mounted) return;
    final result = _repo.bookings();
    setState(() => _bookings = result);
    try {
      await result;
    } on SessionExpiredException catch (error) {
      if (mounted) handleAdminError(context, error);
    } on ApiException {
      // Display the load failure in the list rather than interrupting other screens.
    }
  }

  Future<void> _newBooking() async {
    setState(() => _busy = true);
    try {
      final contacts = await ContactsRepository(client: _contactApi)
          .fetchContacts(category: promotionBusinessCategory);
      if (!mounted) return;
      if (contacts.isEmpty) {
        showAdminSuccess(
          context,
          'Add a Business Contacts listing before booking a promotion.',
        );
        return;
      }
      final choices = {
        for (final contact in contacts) contact.id: contact.name,
      };
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PromotionForm(contacts: choices, save: _repo.create),
      );
      if (saved == true && mounted) await _reload();
    } catch (error) {
      if (mounted) handleAdminError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _payment(Map<String, dynamic> booking) async {
    try {
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PromotionForm(
          booking: booking,
          save: (data) => _repo.recordPayment(booking['id'] as int, data),
        ),
      );
      if (saved == true && mounted) await _reload();
    } catch (error) {
      if (mounted) handleAdminError(context, error);
    }
  }

  Future<void> _change(Map<String, dynamic> row, String action) async {
    if (action == 'payment') {
      await _payment(row);
      return;
    }
    if (action == 'cancel') {
      final approved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cancel booking?'),
          content: const Text(
            'This releases the reserved placements. The booking stays in history.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep booking'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancel booking'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final id = row['id'] as int;
      if (action == 'cancel') {
        await _repo.cancel(id);
      } else {
        await _repo.setPaused(id, action == 'pause');
      }
      if (mounted) await _reload();
    } catch (error) {
      if (mounted) handleAdminError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: adminBackground,
    appBar: AppBar(title: const Text('Promotions')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: _bookings,
      builder: (context, snapshot) => RefreshIndicator(
        onRefresh: _reload,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                const AdminHeaderCard(
                  icon: Icons.campaign_outlined,
                  title: 'Local promotions',
                  subtitle: 'Book placements, record payments and see outstanding balances.',
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _newBooking,
                    icon: const Icon(Icons.add),
                    label: const Text('New booking'),
                  ),
                ),
                const SizedBox(height: 12),
                if (snapshot.connectionState != ConnectionState.done)
                  const LinearProgressIndicator()
                else if (snapshot.hasError)
                  ListTile(
                    title: Text(snapshot.error.toString()),
                    trailing: TextButton(
                      onPressed: _reload,
                      child: const Text('Retry'),
                    ),
                  )
                else if (snapshot.data!.isEmpty)
                  const ListTile(title: Text('No promotion bookings yet.'))
                else
                  for (final row in snapshot.data!) _bookingCard(row),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _bookingCard(Map<String, dynamic> row) {
    final status = row['status'] as String;
    final cancelled = status == 'Cancelled';
    final current = !cancelled && status != 'Expired';
    final received = row['amountReceived'] as num;
    final balance = row['balanceDue'] as num;
    return Card(
      child: ExpansionTile(
        title: Text('#${row['id']} · ${row['businessName']}'),
        subtitle: Text(
          '${_packageNames[row['package']]} · $status · ${row['paymentStatus']}\n'
          '${row['startsOn']} to ${row['endsOn']} (PKT)',
        ),
        children: [
          ListTile(
            title: Text(
              'Billed: ${_pkr(row['amountBilled'])} · Received: ${_pkr(received)}',
            ),
            subtitle: Text(
              cancelled ? 'Booking cancelled' : 'Balance: ${_pkr(balance)}',
            ),
          ),
          for (final item in row['payments'] as List)
            ListTile(
              dense: true,
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(
                '${_pkr(item['amount'])} · ${item['paidOn']} · ${item['method']}',
              ),
              subtitle: item['reference'] == null
                  ? null
                  : Text(item['reference'] as String),
            ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              children: [
                if (!cancelled && balance > 0)
                  FilledButton.tonal(
                    onPressed: _busy ? null : () => _change(row, 'payment'),
                    child: const Text('Record payment'),
                  ),
                if (current)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _change(
                            row,
                            status == 'Paused' ? 'resume' : 'pause',
                          ),
                    child: Text(status == 'Paused' ? 'Resume' : 'Pause'),
                  ),
                if (!cancelled && received == 0)
                  TextButton(
                    onPressed: _busy ? null : () => _change(row, 'cancel'),
                    child: const Text('Cancel booking'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PromotionForm extends StatefulWidget {
  const _PromotionForm({this.contacts, this.booking, required this.save});

  final Map<int, String>? contacts;
  final Map<String, dynamic>? booking;
  final Future<void> Function(Map<String, Object>) save;

  @override
  State<_PromotionForm> createState() => _PromotionFormState();
}

class _PromotionFormState extends State<_PromotionForm> {
  final _money = TextEditingController();
  final _reference = TextEditingController();
  late final _id = _paymentId();
  int? _contact;
  int _package = 1;
  String _method = 'transfer';
  DateTime _start = _today();
  late DateTime _end = DateTime(_start.year, _start.month, _start.day + 29);
  String? _error;
  bool _saving = false;
  bool get _payment => widget.booking != null;

  @override
  void dispose() {
    _money.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _pick(bool start) async {
    final date = await showDatePicker(
      context: context,
      initialDate: start ? _start : _end,
      firstDate: _payment
          ? DateTime(2000)
          : start
          ? _today()
          : _start,
      lastDate: _payment
          ? _today()
          : start
          ? DateTime(_today().year + 5, 12, 1)
          : DateTime(_start.year, _start.month, _start.day + 30),
    );
    if (date == null || !mounted) return;
    setState(() {
      if (start) {
        _start = date;
        _end = DateTime(date.year, date.month, date.day + 29);
      } else {
        _end = date;
      }
    });
  }

  Future<void> _save() async {
    final input = _money.text.trim();
    final amount = double.tryParse(input);
    if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(input) ||
        amount == null ||
        amount <= 0) {
      setState(
        () => _error = 'Enter a positive PKR amount with up to two decimals.',
      );
      return;
    }
    if (!_payment && _contact == null) {
      setState(() => _error = 'Choose a Business Contacts listing.');
      return;
    }
    if (_payment && _method == 'transfer' && _reference.text.trim().isEmpty) {
      setState(() => _error = 'Enter the bank transfer reference.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(
        _payment
            ? {
                'id': _id,
                'amount': amount,
                'paidOn': _date(_start),
                'method': _method,
                'reference': _reference.text.trim(),
              }
            : {
                'contactId': _contact!,
                'package': _package,
                'startsOn': _date(_start),
                'endsOn': _date(_end),
                'amountBilled': amount,
              },
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(_payment ? 'Record payment' : 'New promotion booking'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_payment) ...[
                Text(
                  '${widget.booking!['businessName']} · Due ${_pkr(widget.booking!['balanceDue'])}',
                ),
                DropdownButtonFormField<String>(
                  initialValue: _method,
                  decoration: const InputDecoration(
                    labelText: 'Payment method',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'transfer',
                      child: Text('Bank transfer'),
                    ),
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _method = value!),
                ),
                TextField(
                  controller: _reference,
                  enabled: !_saving,
                  maxLength: 120,
                  decoration: InputDecoration(
                    labelText: _method == 'transfer'
                        ? 'Transfer reference'
                        : 'Receipt reference (optional)',
                  ),
                ),
              ] else ...[
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Business listing',
                  ),
                  items: [
                    for (final entry in widget.contacts!.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(
                          entry.value,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _contact = value),
                ),
                DropdownButtonFormField<int>(
                  initialValue: _package,
                  decoration: const InputDecoration(labelText: 'Package'),
                  items: [
                    for (final entry in _labels.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _package = value!),
                ),
                const SizedBox(height: 8),
                const Text(
                  'The slot is reserved now. It appears after full payment, during the booked dates.',
                ),
              ],
              TextButton(
                onPressed: _saving ? null : () => _pick(true),
                child: Text(
                  '${_payment ? 'Paid on' : 'Starts'}: ${_date(_start)} (PKT)',
                ),
              ),
              if (!_payment)
                TextButton(
                  onPressed: _saving ? null : () => _pick(false),
                  child: Text('Last day: ${_date(_end)} (PKT)'),
                ),
              TextField(
                controller: _money,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: _payment ? 'Received (PKR)' : 'Agreed price (PKR)',
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
    ),
  );
}
