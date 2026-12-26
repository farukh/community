import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../data/repositories/contacts_repository.dart';
import '../../../data/repositories/promotions_repository.dart';
import '../admin_common.dart';
import 'admin_home_creative_dialog.dart';
import 'admin_home_sponsor_stats_dialog.dart';
import 'admin_promotion_drafts_screen.dart';
import '../../promotions/campaign_features.dart';

class AdminPromotionsScreen extends StatefulWidget {
  const AdminPromotionsScreen({
    super.key,
    this.repository,
    this.contactsRepository,
  });

  final PromotionsRepository? repository;
  final ContactsRepository? contactsRepository;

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

const _labels = {1: 'Featured Listing', 2: 'Home Sponsor', 3: 'Both', 4: 'Local Deal (separate)'};
const _packageNames = {
  'Featured': 'Featured Listing',
  'Home': 'Home Sponsor',
  'Both': 'Both',
  'Deal': 'Local Deal (separate)',
};

const _bookingStatuses = [
  'All statuses',
  'Active',
  'Scheduled',
  'Awaiting payment',
  'Paused',
  'Expired',
  'Cancelled',
];

enum _BookingSort {
  latestStart('Latest start', 'startsOn', true),
  earliestStart('Earliest start', 'startsOn', false),
  earliestEnd('Earliest end', 'endsOn', false),
  latestEnd('Latest end', 'endsOn', true);

  const _BookingSort(this.label, this.dateKey, this.descending);
  final String label;
  final String dateKey;
  final bool descending;
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (label) {
      'Active' || 'Paid' => (const Color(0xFFD9F5E5), const Color(0xFF165A36)),
      'Cancelled' => (const Color(0xFFFDE3E3), const Color(0xFF912525)),
      'Awaiting payment' ||
      'Part-paid' ||
      'Unpaid' => (const Color(0xFFFFEBC7), const Color(0xFF75450A)),
      'Scheduled' => (const Color(0xFFDDEEFF), const Color(0xFF184D80)),
      'Paused' => (const Color(0xFFECE4FA), const Color(0xFF573582)),
      _ => (const Color(0xFFEEEEF2), const Color(0xFF46464F)),
    };
    return DecoratedBox(
      key: ValueKey('promotion-badge-$label'),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          label,
          style: TextStyle(
            color: foreground,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _AdminPromotionsScreenState extends State<AdminPromotionsScreen> {
  late final _repo = widget.repository ?? PromotionsRepository();
  final _contactApi = ApiClient();
  late Future<List<Map<String, dynamic>>> _bookings = _repo.bookings();
  bool _busy = false;

  String _status = _bookingStatuses.first;
  _BookingSort _sort = _BookingSort.latestStart;

  List<Map<String, dynamic>> _visible(List<Map<String, dynamic>> rows) {
    final filtered = rows
        .where(
          (row) =>
              _status == _bookingStatuses.first || row['status'] == _status,
        )
        .toList();
    filtered.sort((left, right) {
      // The API returns date-only ISO strings (YYYY-MM-DD).
      final byDate = (left[_sort.dateKey] as String).compareTo(
        right[_sort.dateKey] as String,
      );
      if (byDate == 0) return (right['id'] as int).compareTo(left['id'] as int);
      return _sort.descending ? -byDate : byDate;
    });
    return filtered;
  }

  Widget _listControls() => LayoutBuilder(
    builder: (context, constraints) {
      final narrow = constraints.maxWidth < 340;
      final width = narrow
          ? constraints.maxWidth
          : (constraints.maxWidth - 12) / 2;
      return Wrap(
        spacing: 12,
        runSpacing: 10,
        children: [
          SizedBox(
            width: width,
            child: DropdownButtonFormField<String>(
              key: const ValueKey('promotion-status-filter'),
              initialValue: _status,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Filter by status',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final status in _bookingStatuses)
                  DropdownMenuItem(
                    value: status,
                    child: Text(status, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _status = value);
              },
            ),
          ),
          SizedBox(
            width: width,
            child: DropdownButtonFormField<_BookingSort>(
              key: const ValueKey('promotion-date-sort'),
              initialValue: _sort,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Sort by date',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final sort in _BookingSort.values)
                  DropdownMenuItem(
                    value: sort,
                    child: Text(sort.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _sort = value);
              },
            ),
          ),
        ],
      );
    },
  );

  @override
  void dispose() {
    if (widget.repository == null) _repo.dispose();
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

  Future<bool> _newBooking([Map<String, dynamic>? existing, Map<String, dynamic>? draft]) async {
    setState(() => _busy = true);
    try {
      final categories = await _repo.categories();
      final enabled = {
        for (final row in categories)
          if (row['allowed'] == true)
            row['code'] as String: row['name'] as String,
      };
      final contacts =
          (await (widget.contactsRepository ??
                      ContactsRepository(client: _contactApi))
                  .fetchContacts())
              .where((contact) => enabled.containsKey(contact.category))
              .toList();
      if (!mounted) return false;
      if (contacts.isEmpty) {
        showAdminSuccess(
          context,
          'Enable a promotion category and add a listing to it first.',
        );
        return false;
      }
      final choices = {
        for (final contact in contacts)
          contact.id: '${contact.name} · ${enabled[contact.category]}',
      };
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PromotionForm(
          contacts: choices,
          existing: existing,
          draftContact: draft?['contactId'] as int?,
          draftOffer: draft?['campaignOffer'] as String?,
          save: existing == null
              ? (fields) => _repo.create({ ...fields, if (draft != null) 'previewDraftId': draft['id'] as String })
              : (data) => _repo.edit(existing['id'] as int, data),
        ),
      );
      if (saved == true && mounted) await _reload();
      return saved == true;
    } catch (error) {
      if (mounted) handleAdminError(context, error);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _manageDrafts() async {
    setState(() => _busy = true);
    try {
      final categories = await _repo.categories();
      final enabled = { for (final row in categories) if (row['allowed'] == true)
        row['code'] as String: row['name'] as String };
      final contacts = (await (widget.contactsRepository ?? ContactsRepository(client: _contactApi)).fetchContacts())
          .where((contact) => enabled.containsKey(contact.category));
      final choices = { for (final contact in contacts) contact.id: '${contact.name} · ${enabled[contact.category]}' };
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
        AdminPromotionDraftsScreen(repository: _repo, contacts: choices,
          book: (row) => _newBooking(null, row))));
      if (mounted) await _reload();
    } catch (error) {
      if (mounted) handleAdminError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _manageCategories() async {
    setState(() => _busy = true);
    try {
      final categories = await _repo.categories();
      if (!mounted) return;
      String? saving;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => StatefulBuilder(
            builder: (ctx, update) => PopScope(
              canPop: saving == null,
              child: Scaffold(
                body: SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Promotion categories',
                                    style: Theme.of(ctx).textTheme.titleLarge,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Close promotion categories',
                                  onPressed: saving == null
                                      ? () => Navigator.of(ctx).pop()
                                      : null,
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          Expanded(
                            child: ListView.builder(
                              key: const ValueKey('promotion-categories-list'),
                              itemCount: categories.length + 1,
                              itemBuilder: (context, index) {
                                if (index == 0) {
                                  return const Padding(
                                    padding: EdgeInsets.all(16),
                                    child: Text(
                                      'Turning a category off hides its promotions without cancelling bookings or payments.',
                                    ),
                                  );
                                }
                                final row = categories[index - 1];
                                final code = row['code'] as String;
                                return SwitchListTile(
                                  key: ValueKey('promotion-category-$code'),
                                  title: Text(row['name'] as String),
                                  subtitle: row['canEnable'] == true
                                      ? null
                                      : const Text('Essential service'),
                                  value: row['allowed'] == true,
                                  onChanged:
                                      saving != null || row['canEnable'] != true
                                      ? null
                                      : (enabled) async {
                                          update(() => saving = code);
                                          try {
                                            await _repo.setCategory(
                                              code,
                                              enabled,
                                            );
                                            if (ctx.mounted) {
                                              update(
                                                () => row['allowed'] = enabled,
                                              );
                                            }
                                          } catch (e) {
                                            if (ctx.mounted) {
                                              ScaffoldMessenger.of(ctx)
                                                  .showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                        e is ApiException
                                                            ? e.message
                                                            : 'Could not update the category.',
                                                      ),
                                                    ),
                                                  );
                                            }
                                          } finally {
                                            if (ctx.mounted) {
                                              update(() => saving = null);
                                            }
                                          }
                                        },
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) handleAdminError(context, e);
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

  Future<void> _homeCreative(Map<String, dynamic> row) async {
    setState(() => _busy = true);
    try {
      final id = row['id'] as int;
      final isDeal = row['package'] == 'Deal';
      final creative = isDeal ? await _repo.dealCreative(id) : await _repo.homeCreative(id);
      if (!mounted) return;
      await showDialog<bool>(
        context: context,
        builder: (context) => AdminHomeCreativeDialog(
          name: row['businessName'] as String,
          initial: creative,
          isDeal: isDeal,
          save: (fields) => isDeal ? _repo.setDealCreative(id, fields) : _repo.setHomeCreative(id, fields),
        ),
      );
    } catch (error) {
      if (mounted) handleAdminError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change(Map<String, dynamic> row, String action) async {
    if (action == 'payment') {
      await _payment(row);
      return;
    }
    if (action == 'edit') {
      await _newBooking(row);
      return;
    }
    final hasPayment = (row['amountReceived'] as num) > 0;
    if (action == 'cancel') {
      final approved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cancel booking?'),
          content: Text(
            hasPayment
                ? 'This frees the dates and stops the promotion. The booking and ${_pkr(row['amountReceived'])} received stay in history. No refund is issued by this action.'
                : 'This frees the dates. The cancelled booking stays in history.',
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
        await _repo.cancel(id, paymentAcknowledged: hasPayment);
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
      builder: (context, snapshot) {
        final visible = _visible(snapshot.data ?? const []);
        return RefreshIndicator(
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
                    subtitle: 'Home, Featured and Local Deals are separate placements. Book Local Deals from campaign drafts. Track payments and outstanding balances.',
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _newBooking,
                      icon: const Icon(Icons.add),
                      label: const Text('New booking'),
                    ),
                  ),
                  if (campaignFeaturesEnabled) Align(alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(onPressed: _busy ? null : _manageDrafts,
                      icon: const Icon(Icons.preview_outlined), label: const Text('Campaign drafts & previews'))),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _busy ? null : _manageCategories,
                      icon: const Icon(Icons.category_outlined),
                      label: const Text('Promotion categories'),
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
                  else ...[
                    _listControls(),
                    const SizedBox(height: 12),
                    if (visible.isEmpty)
                      const ListTile(
                        title: Text('No bookings match this status.'),
                      )
                    else
                      for (final row in visible) _bookingCard(row),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _bookingCard(Map<String, dynamic> row) {
    final status = row['status'] as String;
    final isHome = row['package'] == 'Home' || row['package'] == 'Both';
    final isDeal = row['package'] == 'Deal';
    final homeMode = isHome ? (row['sharedHome'] == true ? ' (Shared Home)' : ' (Exclusive Home)') : '';
    final cancelled = status == 'Cancelled';
    final current = !cancelled && status != 'Expired';
    final received = row['amountReceived'] as num;
    final balance = row['balanceDue'] as num;
    return Card(
      key: ValueKey(row['id']),
      child: ExpansionTile(
        title: Text('#${row['id']} · ${row['businessName']}'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${_packageNames[row['package']]}$homeMode'),
            Text('${row['startsOn']} to ${row['endsOn']} (PKT)'),
            const SizedBox(height: 5),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _StatusBadge(status),
                if (row['paymentStatus'] is String &&
                    row['paymentStatus'] != 'Void')
                  _StatusBadge(row['paymentStatus'] as String),
              ],
            ),
          ],
        ),
        children: [
          ListTile(
            title: Text(
              'Billed: ${_pkr(row['amountBilled'])} · Received: ${_pkr(received)}',
            ),
            subtitle: Text(
              cancelled
                  ? (received > 0
                        ? 'Booking cancelled. Payments remain recorded.'
                        : 'Booking cancelled')
                  : 'Balance: ${_pkr(balance)}',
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
                if (current && (isHome || isDeal))
                  TextButton(
                    onPressed: _busy ? null : () => _homeCreative(row),
                    child: Text(isDeal ? 'Local Deal design' : 'Home sponsor design'),
                  ),
                if (isDeal) const Text('Local Deal performance stats not available yet.'),
                if (row['package'] == 'Home' || row['package'] == 'Both')
                  TextButton(
                    onPressed: _busy ? null : () => showDialog<void>(
                      context: context,
                      builder: (_) => AdminHomeSponsorStatsDialog(
                        repository: _repo,
                        bookingId: row['id'] as int,
                        business: row['businessName'] as String,
                        bookingStart: DateTime.parse(row['startsOn'] as String),
                        bookingEnd: DateTime.parse(row['endsOn'] as String),
                      ),
                    ),
                    child: const Text('Home sponsor stats'),
                  ),
                if (current && received == 0)
                  TextButton(
                    onPressed: _busy ? null : () => _change(row, 'edit'),
                    child: const Text('Edit booking'),
                  ),
                if (!cancelled)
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
  const _PromotionForm({
    this.contacts,
    this.booking,
    this.existing,
    this.draftContact,
    this.draftOffer,
    required this.save,
  });

  final Map<int, String>? contacts;
  final Map<String, dynamic>? booking;
  final Map<String, dynamic>? existing;
  final int? draftContact;
  final String? draftOffer;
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
  bool _sharedHome = false;
  String _method = 'transfer';
  DateTime _start = _today();
  late DateTime _end = DateTime(_start.year, _start.month, _start.day + 29);
  String? _error;
  bool _saving = false;
  bool get _payment => widget.booking != null;
  bool get _editingDeal => widget.existing?['package'] == 'Deal';
  bool get _canChooseDeal => campaignFeaturesEnabled && (_editingDeal || widget.draftOffer?.trim().isNotEmpty == true);
  bool get _isHome => _package == 2 || _package == 3;

  @override
  void initState() {
    super.initState();
    final row = widget.existing;
    if (widget.draftContact != null) {
      _contact = widget.contacts!.containsKey(widget.draftContact) ? widget.draftContact : null;
      _package = 2;
      _sharedHome = true;
    }
    if (row == null) return;
    final contact = row['contactId'] as int;
    _contact = widget.contacts!.containsKey(contact) ? contact : null;
    _package = switch (row['package']) {
      'Home' => 2,
      'Both' => 3,
      'Deal' => 4,
      _ => 1,
    };
    _sharedHome = row['sharedHome'] == true;
    final originalStart = DateTime.parse(row['startsOn'] as String);
    _start = originalStart.isBefore(_today()) ? _today() : originalStart;
    _end = DateTime.parse(row['endsOn'] as String);
    _money.text = (row['amountBilled'] as num).toStringAsFixed(2);
  }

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
                'sharedHome': _isHome && _sharedHome,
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
      title: Text(
        _payment
            ? 'Record payment'
            : widget.existing != null
            ? 'Edit promotion booking'
            : widget.draftContact != null ? 'Book approved draft' : 'New promotion booking',
      ),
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
                  initialValue: _contact,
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
                  onChanged: _saving || _editingDeal || widget.draftContact != null
                      ? null
                      : (value) => setState(() => _contact = value),
                ),
                DropdownButtonFormField<int>(
                  initialValue: _package,
                  decoration: const InputDecoration(labelText: 'Placement package'),
                  items: [
                    for (final entry in _labels.entries)
                      if ((_editingDeal ? entry.key == 4 : (widget.draftContact == null || entry.key != 1)) &&
                          (entry.key != 4 || _canChooseDeal)) DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() {
                        if (value == 4 && _package != 4) _end = _start;
                        _package = value!;
                      }),
                ),
                if (_isHome)
                  DropdownButtonFormField<bool>(
                    initialValue: _sharedHome,
                    decoration: const InputDecoration(
                      labelText: 'Home rotation',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: false,
                        child: Text('Exclusive Home'),
                      ),
                      DropdownMenuItem(value: true, child: Text('Shared Home')),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _sharedHome = value!),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'Featured = Contacts; Home = Home sponsor; Both = Home and Contacts. Local Deal = separate paid offer without any Home or Featured slot. Home rotates if Shared. All bookings appear after full payment during booked dates.',
                ),
                if (campaignFeaturesEnabled && widget.draftContact != null && !_canChooseDeal)
                  const Text('To book a Local Deal, first enter an offer in the saved campaign draft.'),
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
