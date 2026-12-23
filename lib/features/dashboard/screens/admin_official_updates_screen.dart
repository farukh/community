import 'package:flutter/material.dart';

import '../../../data/repositories/official_updates_repository.dart';
import '../admin_common.dart';

class AdminOfficialUpdatesScreen extends StatefulWidget {
  const AdminOfficialUpdatesScreen({super.key});

  @override
  State<AdminOfficialUpdatesScreen> createState() => _AdminOfficialUpdatesScreenState();
}

class _AdminOfficialUpdatesScreenState extends State<AdminOfficialUpdatesScreen> {
  final _repo = OfficialUpdatesRepository();
  late Future<List<OfficialNotice>> _items = _repo.fetch(admin: true);
  bool _busy = false;

  void _reload() => setState(() => _items = _repo.fetch(admin: true));

  Future<void> _edit([OfficialNotice? item]) async {
    final input = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _NoticeEditor(item: item),
    );
    if (!mounted || input == null) return;
    setState(() => _busy = true);
    try {
      await _repo.save(item?.id, input);
      if (!mounted) return;
      showAdminSuccess(context, 'Notice saved');
      _reload();
    } catch (error) {
      if (mounted) handleAdminError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _repo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: buildAdminAppBar('Official Updates', onRefresh: _busy ? null : _reload),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _busy ? null : () => _edit(),
      icon: const Icon(Icons.add),
      label: const Text('New notice'),
    ),
    body: FutureBuilder<List<OfficialNotice>>(
      future: _items,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: TextButton(
            onPressed: _reload,
            child: const Text('Could not load notices. Try again'),
          ));
        }
        final items = snapshot.data ?? const <OfficialNotice>[];
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          children: [
            const Text('Show or hide the entire noticeboard in Admin → Community Services. Publishing here does not send a push notification.'),
            if (items.isEmpty) const ListTile(title: Text('No notices yet.')),
            for (final item in items)
              Card(child: ListTile(
                title: Text(item.title),
                subtitle: Text('${item.category} · ${item.publishedAt == null ? "Draft" : item.expired ? "Expired" : "Published"}'),
                trailing: const Icon(Icons.edit_outlined),
                onTap: _busy ? null : () => _edit(item),
              )),
          ],
        );
      },
    ),
  );
}

class _NoticeEditor extends StatefulWidget {
  const _NoticeEditor({this.item});
  final OfficialNotice? item;

  @override
  State<_NoticeEditor> createState() => _NoticeEditorState();
}

class _NoticeEditorState extends State<_NoticeEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.item?.title);
  late final _source = TextEditingController(text: widget.item?.source);
  late final _body = TextEditingController(text: widget.item?.body);
  late String _category = widget.item?.category ?? 'General';
  late bool _published = widget.item?.publishedAt != null && widget.item?.expired != true;
  late DateTime? _expires = widget.item?.expiresAt;

  @override
  void dispose() {
    _title.dispose();
    _source.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _chooseExpiry() async {
    final today = DateTime.now().toUtc().add(const Duration(hours: 5));
    final first = DateTime(today.year, today.month, today.day);
    final day = await showDatePicker(
      context: context, firstDate: first, lastDate: DateTime(first.year + 5),
      initialDate: first,
      helpText: 'Last day visible (Pakistan time)',
    );
    if (mounted && day != null) {
      setState(() => _expires = DateTime.utc(day.year, day.month, day.day + 1, -5));
    }
  }

  String _expiryLabel(BuildContext context) {
    final expires = _expires;
    if (expires == null) return 'No expiry (optional)';
    final last = expires.toUtc().add(const Duration(hours: 5))
        .subtract(const Duration(seconds: 1));
    return 'Through ${MaterialLocalizations.of(context).formatMediumDate(last)} PKT';
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    if (_published && _expires?.isAfter(DateTime.now()) == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Set a future expiry or clear it before publishing.')),
      );
      return;
    }
    Navigator.of(context).pop({
      'title': _title.text.trim(),
      'source': _source.text.trim(),
      'body': _body.text.trim(),
      'category': _category,
      'published': _published,
      'expiresAt': _expires?.toUtc().toIso8601String(),
    });
  }

  Widget _field(TextEditingController controller, String label, int max, {int lines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextFormField(
          controller: controller, maxLength: max, minLines: lines, maxLines: lines,
          decoration: InputDecoration(labelText: label),
          validator: (value) => value == null || value.trim().isEmpty ? 'Required' : null,
        ),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.item == null ? 'New notice' : 'Edit notice'),
    scrollable: true,
    content: SizedBox(width: 500, child: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _field(_title, 'Title', 120),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'Category'),
            items: officialNoticeCategories.map((category) =>
                DropdownMenuItem(value: category, child: Text(category))).toList(),
            onChanged: (category) => setState(() => _category = category ?? 'General'),
          ),
          _field(_source, 'Source (e.g. community office)', 100),
          _field(_body, 'Notice', 3000, lines: 4),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(_expiryLabel(context)),
            onTap: _chooseExpiry,
            trailing: IconButton(
              tooltip: 'Clear expiry',
              onPressed: _expires == null ? null : () => setState(() => _expires = null),
              icon: const Icon(Icons.clear),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Published'),
            subtitle: const Text('Turn off to keep or return this notice to draft.'),
            value: _published,
            onChanged: (value) => setState(() => _published = value),
          ),
        ],
      ),
    )),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}
