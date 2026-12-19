import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/repositories/promotions_repository.dart';
import 'whatsapp_button.dart';
import 'sponsor_creative.dart';

class HomeSponsor extends StatefulWidget {
  const HomeSponsor({super.key, this.repository, this.isActive = true});
  final PromotionsRepository? repository;
  final bool isActive;

  @override
  State<HomeSponsor> createState() => _HomeSponsorState();
}

class _HomeSponsorState extends State<HomeSponsor> with WidgetsBindingObserver {
  late final _repository = widget.repository ?? PromotionsRepository();
  HomeSponsorSnapshot? _placement;
  bool _readCache = false;
  bool _loading = false;
  Timer? _refresh;
  Timer? _expiry;
  // Start at a random sponsored card per Home open, with manual navigation.
  int _offset = Random().nextInt(6);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_reload());
    _refresh = Timer.periodic(const Duration(minutes: 5), (_) => _reload());
  }

  @override
  void didUpdateWidget(covariant HomeSponsor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      unawaited(_reload());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_reload());
  }

  Future<void> _reload() async {
    if (!mounted || !widget.isActive || _loading) return;
    _loading = true;
    try {
      if (!_readCache) {
        _readCache = true;
        final cached = await _repository.readCachedHomeSponsors();
        if (!mounted) return;
        if (cached != null) _show(cached);
      }
      final snapshot = await _repository.fetchHomeSponsors();
      if (!mounted) return;
      _show(snapshot);
      await _repository.saveHomeSponsors(snapshot);
    } catch (_) {
      if (mounted && _placement?.freshAt(_repository.now()) != true) {
        // Unversioned legacy placements are live-only, never a fallback.
        _show(null);
      }
    } finally {
      _loading = false;
    }
  }

  void _show(HomeSponsorSnapshot? snapshot) {
    _expiry?.cancel();
    final expiresAt = snapshot?.expiresAt;
    final now = _repository.now();
    if (expiresAt != null && !expiresAt.isAfter(now)) snapshot = null;
    setState(() => _placement = snapshot);
    if (expiresAt != null && snapshot != null) {
      _expiry = Timer(expiresAt.difference(now), () => _show(null));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    _expiry?.cancel();
    if (widget.repository == null) _repository.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final placement = _placement;
    final sponsors =
        placement != null &&
            (placement.expiresAt == null ||
                placement.freshAt(_repository.now()))
        ? placement.sponsors
        : const <Map<String, dynamic>>[];
    if (sponsors.isEmpty) return const SizedBox.shrink();
    final index = _offset % sponsors.length;
    final business = sponsors[index];
    final name = business['name'];
    if (name is! String || name.isEmpty) return const SizedBox.shrink();
    final image = decodeSponsorImage(business['homeImage']);
    final description = business['description'] as String?;
    final categoryName = (business['categoryName'] as String?)?.trim();
    final phone =
        (business['phoneNumber'] ?? business['secondaryNumber']) as String?;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12, bottom: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF9EB),
        border: Border.all(color: const Color(0xFFE8CF91)),
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Sponsored', style: TextStyle(fontSize: 12)),
              ),
              if (sponsors.length > 1) ...[
                IconButton(
                  tooltip: 'Previous sponsor',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () =>
                      setState(() => _offset = (index - 1) % sponsors.length),
                ),
                Text('${index + 1} / ${sponsors.length}'),
                IconButton(
                  tooltip: 'Next sponsor',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => setState(() => _offset = index + 1),
                ),
              ],
            ],
          ),
          if (image != null)
            SponsorCreative(
              name: name,
              category: categoryName,
              image: image,
              visitingCard: business['showVisitingCard'] == true,
              phone: phone,
              whatsApp: business['whatsAppNumber'] as String?,
            )
          else ...[
            Text(name, style: Theme.of(context).textTheme.titleMedium),
            if (categoryName != null && categoryName.isNotEmpty)
              Text(
                categoryName,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            if (description != null && description.isNotEmpty)
              Text(description),
            if (phone != null && phone.trim().isNotEmpty)
              TextButton.icon(
                icon: const Icon(Icons.call_outlined),
                label: Text('Call $phone'),
                onPressed: () async {
                  final launched = await launchUrl(
                    Uri(scheme: 'tel', path: phone),
                  );
                  if (!launched && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Could not open the dialer.'),
                      ),
                    );
                  }
                },
              ),
            WhatsAppButton(number: business['whatsAppNumber'] as String?),
          ],
        ],
      ),
    );
  }
}
