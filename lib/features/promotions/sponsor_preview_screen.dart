import 'dart:async';
import 'package:flutter/material.dart';

import '../../data/repositories/promotions_repository.dart';
import '../home/home_screen.dart';
import 'campaign_features.dart';

class SponsorPreviewScreen extends StatefulWidget {
  const SponsorPreviewScreen({super.key, this.initialCode, this.repository});
  final String? initialCode;
  final PromotionsRepository? repository;

  @override
  State<SponsorPreviewScreen> createState() => _SponsorPreviewScreenState();
}

class _SponsorPreviewScreenState extends State<SponsorPreviewScreen> {
  late final _repo = widget.repository ?? PromotionsRepository();
  late final _code = TextEditingController(text: widget.initialCode ?? '');
  Map<String, dynamic>? _business;
  Timer? _refresh;
  Timer? _expiry;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialCode != null) unawaited(_load());
  }

  Future<void> _load() async {
    if (_loading || !mounted) return;
    _refresh?.cancel();
    final code = _code.text.trim();
    if (!campaignFeaturesEnabled || !validSponsorPreviewCode(code)) {
      setState(() { _business = null; _error = 'Enter a valid private preview code.'; });
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final data = await _repo.readPrivatePreview(code);
      final business = data['business'] as Map<String, dynamic>;
      final expiry = DateTime.parse(data['expiresAtUtc'] as String);
      if (!expiry.isAfter(_repo.now()) || business['bookingId'] != null) {
        throw const FormatException('Inactive preview');
      }
      if (!mounted) return;
      setState(() => _business = business);
      // Revalidate, never cache; an edited/revoked/converted link disappears.
      _expiry?.cancel();
      _expiry = Timer(expiry.difference(_repo.now()), () {
        if (mounted) setState(() { _business = null; _error = 'This preview has expired.'; });
      });
      _refresh = Timer(const Duration(seconds: 30), _load);
    } catch (_) {
      if (mounted) setState(() { _business = null; _error = 'Preview unavailable or expired. Ask the sender for a new link.'; });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_business != null) return HomeScreen(previewBusiness: _business);
    return Scaffold(
      appBar: AppBar(title: const Text('Private sponsor preview')),
      body: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
          const Text('View a sponsor design without publishing it. Preview links expire after 24 hours.'),
          const SizedBox(height: 12),
          TextField(controller: _code, enabled: !_loading,
            decoration: const InputDecoration(labelText: 'Preview code'), autocorrect: false,
            enableSuggestions: false),
          const SizedBox(height: 12),
          FilledButton(onPressed: _loading ? null : _load, child: Text(_loading ? 'Opening…' : 'Open preview')),
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]),
      )),
    );
  }

  @override
  void dispose() {
    _refresh?.cancel(); _expiry?.cancel(); _code.dispose();
    if (widget.repository == null) _repo.dispose();
    super.dispose();
  }
}
