import 'package:flutter/material.dart';

import '../../../data/models/community_service_model.dart';
import '../../../data/repositories/community_services_repository.dart';
import '../../community_services/community_services_scope.dart';

class AdminCommunityServicesScreen extends StatefulWidget {
  const AdminCommunityServicesScreen({super.key});

  @override
  State<AdminCommunityServicesScreen> createState() =>
      _AdminCommunityServicesScreenState();
}

class _AdminCommunityServicesScreenState
    extends State<AdminCommunityServicesScreen> {
  final _repository = CommunityServicesRepository();
  late var _data = _repository.fetchAdmin();

  @override
  void dispose() {
    _repository.dispose();
    super.dispose();
  }

  void _reload() => setState(() => _data = _repository.fetchAdmin());

  Future<void> _form({
    required String title,
    required Map<String, (String, String?)> fields,
    required Future<void> Function(Map<String, dynamic>) save,
    Widget Function(StateSetter)? extra,
  }) async {
    final controllers = {
      for (final entry in fields.entries)
        entry.key: TextEditingController(text: entry.value.$2),
    };
    String? error;
    var busy = false;
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => PopScope(
          canPop: !busy,
          child: AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in fields.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TextField(
                          controller: controllers[entry.key],
                          enabled: !busy,
                          decoration: InputDecoration(
                            labelText: entry.value.$1,
                          ),
                        ),
                      ),
                    if (extra != null)
                      IgnorePointer(
                        ignoring: busy,
                        child: extra(setDialogState),
                      ),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setDialogState(() {
                          busy = true;
                          error = null;
                        });
                        try {
                          await save({
                            for (final entry in controllers.entries)
                              entry.key: entry.value.text.trim().isEmpty
                                  ? null
                                  : entry.value.text.trim(),
                          });
                          if (context.mounted) Navigator.pop(context, true);
                        } catch (e) {
                          if (context.mounted) {
                            setDialogState(() {
                              busy = false;
                              error = e.toString();
                            });
                          }
                        }
                      },
                child: Text(busy ? 'Saving…' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
    // The route may still be animating away after its result is delivered.
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    });
    if (changed == true && mounted) {
      await CommunityServicesScope.refresh(context);
      if (!mounted) return;
      _reload();
    }
  }

  Future<void> _contact(CommunityServiceContact? c) => _form(
    title: c == null ? 'Add shared contact' : 'Edit shared contact',
    fields: {
      'name': ('Name', c?.name),
      'label': ('Primary number label', c?.label),
      'phone': ('Primary phone', c?.phone),
      'secondLabel': ('Second number label', c?.secondLabel),
      'secondPhone': ('Second phone', c?.secondPhone),
      'whatsAppPhone': ('WhatsApp (+country code)', c?.whatsAppPhone),
      'bookingUrl': ('Official booking link (HTTPS)', c?.bookingUrl),
      'lastVerifiedOn': ('Last verified (YYYY-MM-DD)', c?.lastVerifiedOn),
    },
    save: (input) => _repository.saveContact(c?.id, input),
  );

  Future<void> _section(
    CommunityServiceSection? s,
    List<CommunityServiceContact> contacts,
    Set<String> existingKeys,
    Map<String, String> promotionCategories,
  ) {
    var status = s?.status ?? 'hidden';
    var featuredCategory = s?.featuredCategoryCode ?? '';
    if (!promotionCategories.containsKey(featuredCategory)) {
      featuredCategory = '';
    }
    final ids = s?.contacts.map((c) => c.id).toList() ?? <String>[];
    final byId = {for (final c in contacts) c.id: c};
    final essential = const {
      'water_filtration',
      'water_supply',
      'shuttle',
    }.contains(s?.key);
    return _form(
      title: s == null ? 'Add custom section' : 'Edit ${s.title}',
      fields: {
        if (s == null) 'key': ('Unique key (e.g. filter_plant_2)', null),
        'title': ('Title', s?.title),
        'notice': ('Notice', s?.notice),
        'hours': ('Hours', s?.hours),
        'directionsUrl': ('Directions link (HTTPS)', s?.directionsUrl),
        'sortOrder': ('Display order', '${s?.sortOrder ?? 0}'),
      },
      extra: (setDialogState) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!essential)
            DropdownButton<String>(
              isExpanded: true,
              value: status,
              items: const [
                DropdownMenuItem(value: 'open', child: Text('Open')),
                DropdownMenuItem(
                  value: 'temporarily_closed',
                  child: Text('Temporarily closed'),
                ),
                DropdownMenuItem(value: 'hidden', child: Text('Hidden')),
              ],
              onChanged: (v) {
                if (v != null) setDialogState(() => status = v);
              },
            ),
          if (s?.key == 'local_rides')
            DropdownButton<String>(
              isExpanded: true,
              value: featuredCategory,
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('No sponsored ride listings'),
                ),
                for (final category in promotionCategories.entries)
                  DropdownMenuItem(
                    value: category.key,
                    child: Text('Sponsored: ${category.value}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setDialogState(() => featuredCategory = v);
              },
            ),
          const Text('Contacts (in display order)'),
          for (final (index, id) in ids.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(byId[id]?.name ?? ''),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Move up',
                    icon: const Icon(Icons.arrow_upward),
                    onPressed: index == 0
                        ? null
                        : () => setDialogState(() {
                            ids.removeAt(index);
                            ids.insert(index - 1, id);
                          }),
                  ),
                  IconButton(
                    tooltip: 'Remove from this section',
                    icon: const Icon(Icons.close),
                    onPressed: () => setDialogState(() => ids.remove(id)),
                  ),
                ],
              ),
            ),
          if (contacts.any((c) => !ids.contains(c.id)))
            DropdownButton<String>(
              isExpanded: true,
              hint: const Text('Add a saved contact'),
              items: [
                for (final c in contacts.where((c) => !ids.contains(c.id)))
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) {
                if (v != null) setDialogState(() => ids.add(v));
              },
            ),
        ],
      ),
      save: (input) async {
        final key = s?.key ?? input.remove('key') as String?;
        if (key == null ||
            !RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(key) ||
            (s == null && existingKeys.contains(key))) {
          throw const FormatException(
            'Use a new key with lowercase letters, numbers or underscores.',
          );
        }
        final sort = int.tryParse(input['sortOrder'] as String? ?? '0');
        if (sort == null) {
          throw const FormatException('Display order must be a number.');
        }
        await _repository.saveSection(key, {
          ...input,
          'status': status,
          'sortOrder': sort,
          'contactIds': ids,
          'featuredCategoryCode': featuredCategory.isEmpty
              ? null
              : featuredCategory,
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Community Services')),
    body: FutureBuilder(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: OutlinedButton(
              onPressed: _reload,
              child: Text('Try again: ${snapshot.error}'),
            ),
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final keys = data.sections.map((s) => s.key).toSet();
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Save a number once, then add it to any section that uses it.',
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  onPressed: () => _contact(null),
                  label: const Text('Add shared contact'),
                ),
                for (final c in data.contacts)
                  ListTile(
                    title: Text(c.name),
                    subtitle: Text(
                      c.lastVerifiedOn == null
                          ? 'Not marked verified'
                          : 'Verified ${c.lastVerifiedOn}',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _contact(c),
                  ),
                const Divider(),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  onPressed: () => _section(
                    null,
                    data.contacts,
                    keys,
                    data.promotionCategories,
                  ),
                  label: const Text('Add custom section'),
                ),
                for (final s in data.sections)
                  ListTile(
                    title: Text(s.title),
                    subtitle: Text(
                      '${s.status.replaceAll('_', ' ')} · ${s.contacts.length} contacts',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _section(
                      s,
                      data.contacts,
                      keys,
                      data.promotionCategories,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
