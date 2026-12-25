import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../data/repositories/promotions_repository.dart';
import '../../promotions/campaign_features.dart';
import '../admin_common.dart';
import 'admin_home_creative_dialog.dart';

/// Drafts have no slots, billing, payments, or resident visibility.
class AdminPromotionDraftsScreen extends StatefulWidget {
  const AdminPromotionDraftsScreen({super.key, required this.repository,
    required this.contacts, required this.book});
  final PromotionsRepository repository;
  final Map<int, String> contacts;
  final Future<bool> Function(Map<String, dynamic>) book;

  @override
  State<AdminPromotionDraftsScreen> createState() => _AdminPromotionDraftsScreenState();
}

class _AdminPromotionDraftsScreenState extends State<AdminPromotionDraftsScreen> {
  late Future<List<Map<String, dynamic>>> _rows = widget.repository.drafts();
  bool _busy = false;

  Future<void> _reload() async {
    if (!mounted) return;
    final future = widget.repository.drafts();
    setState(() => _rows = future);
    try { await future; } catch (_) {}
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try { await action(); }
    catch (error) { if (mounted) handleAdminError(context, error); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _edit([Map<String, dynamic>? row]) => _run(() async {
    int? contact = row?['contactId'] as int?;
    if (row == null) {
      if (widget.contacts.isEmpty) {
        showAdminSuccess(context, 'Enable a promotion category and add a listing first.');
        return;
      }
      contact = await showDialog<int>(context: context, builder: (_) =>
        SimpleDialog(title: const Text('Choose business'), children: [
          for (final entry in widget.contacts.entries)
            SimpleDialogOption(onPressed: () => Navigator.of(context).pop(entry.key),
              child: Text(entry.value)),
        ]));
    }
    if (!mounted || contact == null) return;
    final initial = row == null ? <String, dynamic>{}
        : await widget.repository.draft(row['id'] as String);
    if (!mounted) return;
    final saved = await showDialog<bool>(context: context, builder: (_) =>
      AdminHomeCreativeDialog(
        name: row?['businessName'] as String? ?? widget.contacts[contact]!,
        initial: initial,
        isDraft: true,
        save: (fields) => widget.repository.saveDraft(row?['id'] as String?,
          {...fields, 'contactId': contact!}),
      ));
    if (saved == true) await _reload();
  });

  Future<void> _share(Map<String, dynamic> row) => _run(() async {
    final share = await widget.repository.shareDraft(row['id'] as String);
    if (!mounted) return;
    final code = share['token'] as String;
    final link = sponsorPreviewLink(code);
    final expiration = DateTime.parse(share['expiresAtUtc'] as String)
      .toUtc().add(const Duration(hours: 5)).toString().substring(0, 16);
    await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Private, 24-hour preview'),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Send this privately to the client. Anyone with the link can view this design until it expires. New links invalidate old ones.'),
        const SizedBox(height: 10),
        SelectableText(link),
        const SizedBox(height: 8),
        const Text('Android Internal Testing: More → Enter sponsor preview code.'),
        SelectableText(code),
        Text('Expires: $expiration PKT'),
      ]),
      actions: [
        TextButton(onPressed: () async {
          await Clipboard.setData(ClipboardData(text: link));
          if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Link copied')));
        }, child: const Text('Copy link')),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ],
    ));
    await _reload();
  });

  Future<void> _confirm(Map<String, dynamic> row, {required bool discard}) => _run(() async {
    final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(discard ? 'Discard draft?' : 'Revoke private link?'),
      content: Text(discard ? 'The draft and all associated preview access will be removed.'
          : 'The client will no longer be able to open the preview. The draft remains.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
      ],
    ));
    if (yes != true) return;
    if (discard) { await widget.repository.discardDraft(row['id'] as String); }
    else { await widget.repository.revokeDraft(row['id'] as String); }
    await _reload();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Campaign drafts & previews')),
    body: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 840),
      child: FutureBuilder<List<Map<String, dynamic>>>(future: _rows, builder: (context, snapshot) =>
        ListView(padding: const EdgeInsets.all(16), children: [
          const AdminHeaderCard(icon: Icons.preview_outlined,
            title: 'Design first. Book after approval.',
            subtitle: 'Design a card or banner and optional Local Deals offer. Drafts do not reserve placement or require payment. Share a 24-hour preview, then choose the Home placement and record payment after approval.'),
          Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
            onPressed: _busy ? null : () => _edit(), icon: const Icon(Icons.add),
            label: const Text('New draft'))),
          if (snapshot.connectionState != ConnectionState.done) const LinearProgressIndicator()
          else if (snapshot.hasError) ListTile(title: const Text('Could not load campaign drafts'),
            trailing: TextButton(onPressed: _reload, child: const Text('Retry')))
          else if (snapshot.data!.isEmpty) const ListTile(title: Text('No campaign drafts yet.'))
          else for (final row in snapshot.data!) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(row['businessName'] as String, style: Theme.of(context).textTheme.titleMedium),
              if (row['campaignOffer'] != null) Text(row['campaignOffer'] as String),
              const Text('Draft · not booked or published'),
              if (row['expiresAtUtc'] != null)
                const Text('A link has been issued; creating a new one revokes it.'),
              Wrap(spacing: 8, children: [
                TextButton(onPressed: _busy ? null : () => _edit(row), child: const Text('Edit design')),
                TextButton(onPressed: _busy ? null : () => _share(row), child: const Text('Share private preview')),
                TextButton(onPressed: _busy ? null : () => _confirm(row, discard: false), child: const Text('Revoke link')),
                FilledButton.tonal(onPressed: _busy ? null : () => _run(() async {
                  if (await widget.book(row)) await _reload();
                }), child: const Text('Book approved draft')),
                TextButton(onPressed: _busy ? null : () => _confirm(row, discard: true), child: const Text('Discard')),
              ]),
            ],
          ))),
        ]),
      ),
    )),
  );
}
