import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/repositories/promotions_repository.dart';
import 'whatsapp_button.dart';
import 'sponsor_creative.dart';
import 'campaign_features.dart';

class HomeSponsor extends StatefulWidget {
  const HomeSponsor({super.key, this.repository, this.isActive = true, this.previewBusiness});
  final PromotionsRepository? repository;
  final bool isActive;
  final Map<String, dynamic>? previewBusiness;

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
  Timer? _trialExpiry;
  Timer? _rotation;
  Timer? _viewTimer;
  final _card = GlobalKey();
  final _lastEvent = <(int, String), DateTime>{};
  int? _viewCandidate;
  int _ticksVisible = 0;
  bool _recordedView = false;
  bool _livePlacement = false;
  bool _rotationPaused = false;
  bool _cardOpen = false;
  bool _foreground = true;
  static const _sponsorInterval = Duration(seconds: 5);

  // Spread the starting position across eligible shared sponsors.
  int _offset = Random().nextInt(6);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.previewBusiness != null) return;
    unawaited(_reload());
    _refresh = Timer.periodic(campaignFeaturesEnabled
        ? const Duration(seconds: 30) : const Duration(minutes: 5), (_) => _reload());
  }

  @override
  void didUpdateWidget(covariant HomeSponsor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive != oldWidget.isActive) {
      if (!widget.isActive) _removeTrial(includeDeals: true);
      _restartRotation();
      _restartViewCheck();
      if (widget.isActive) unawaited(_reload());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _removeTrial(includeDeals: true);
    _restartRotation();
    _restartViewCheck();
    if (_foreground) unawaited(_reload());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restartRotation();
  }

  List<Map<String, dynamic>> get _sponsors {
    if (widget.previewBusiness != null) return [widget.previewBusiness!];
    final placement = _placement;
    return placement != null &&
            (placement.expiresAt == null || placement.freshAt(_repository.now()))
        ? placement.sponsors.where((row) => !isPromotionTrial(row) ||
            (_foreground && widget.isActive && _livePlacement &&
             promotionTrialExpiry(row)?.isAfter(_repository.now()) == true)).toList()
        : const <Map<String, dynamic>>[];
  }

  bool get _reduceMotion =>
      MediaQuery.maybeOf(context)?.disableAnimations == true;

  void _restartRotation() {
    _rotation?.cancel();
    if (!mounted || !widget.isActive || !_foreground || _cardOpen ||
        _rotationPaused || _reduceMotion || _sponsors.length < 2) {
      return;
    }
    _rotation = Timer.periodic(_sponsorInterval, (_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      final count = _sponsors.length;
      if (count > 1) setState(() => _offset = (_offset + 1) % count);
    });
  }

  void _restartViewCheck() {
    _viewTimer?.cancel();
    _viewCandidate = null;
    _ticksVisible = 0;
    _recordedView = false;
    if (!mounted || !_livePlacement || !_foreground || !widget.isActive ||
        !_sponsors.any((item) => item['bookingId'] is int)) {
      return;
    }
    _viewTimer = Timer.periodic(const Duration(milliseconds: 500), _checkView);
  }

  void _checkView(Timer _) {
    final sponsors = _sponsors;
    final booking = sponsors.isEmpty
        ? null
        : sponsors[_offset % sponsors.length]['bookingId'];
    final id = !_cardOpen && ModalRoute.of(context)?.isCurrent != false &&
            booking is int && _mostlyOnScreen()
        ? booking
        : null;
    if (id != _viewCandidate) {
      _viewCandidate = id;
      _ticksVisible = 0;
      _recordedView = false;
      return;
    }
    if (id != null && !_recordedView && ++_ticksVisible >= 2) {
      _recordedView = true;
      _track(id, 'impression');
    }
  }

  bool _mostlyOnScreen() {
    final render = _card.currentContext?.findRenderObject();
    final screen = MediaQuery.maybeSizeOf(context);
    if (render is! RenderBox || !render.attached || !render.hasSize ||
        render.size.isEmpty || screen == null) return false;
    final rect = render.localToGlobal(Offset.zero) & render.size;
    if (!rect.isFinite) return false;
    var clip = Offset.zero & screen;
    final Object? viewport = RenderAbstractViewport.maybeOf(render);
    if (viewport is RenderBox && viewport.attached && viewport.hasSize) {
      clip = clip.intersect(viewport.localToGlobal(Offset.zero) & viewport.size);
    }
    final visible = rect.intersect(clip);
    return !visible.isEmpty &&
        visible.width * visible.height >= rect.width * rect.height / 2;
  }

  void _track(Object? booking, String kind) {
    if (widget.previewBusiness != null || !_livePlacement || booking is! int ||
        !_sponsors.any((sponsor) => sponsor['bookingId'] == booking)) {
      return;
    }
    final now = _repository.now();
    final key = (booking, kind);
    final previous = _lastEvent[key];
    final interval = Duration(seconds: kind == 'impression' ? 30 : 2);
    if (previous != null && now.difference(previous) < interval) return;
    _lastEvent.removeWhere((_, time) =>
      now.difference(time) >= const Duration(seconds: 30));
    _lastEvent[key] = now;
    unawaited(_repository.reportHomeSponsorEvent(booking, kind));
  }

  void _moveTo(int offset) {
    setState(() => _offset = offset);
    _restartRotation();
  }

  void _cardVisibilityChanged(bool open) {
    if (!mounted) return;
    _cardOpen = open;
    _restartRotation();
  }

  Future<void> _reload() async {
    if (!mounted || widget.previewBusiness != null || !widget.isActive || !_foreground || _loading) return;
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
      _show(widget.isActive && _foreground ? snapshot : snapshot.paidOnly, live: true);
      await _repository.saveHomeSponsors(snapshot);
    } catch (_) {
      _livePlacement = false;
      _removeTrial(includeDeals: true);
      _restartViewCheck();
      if (mounted && _placement?.freshAt(_repository.now()) != true) {
        // Unversioned legacy placements are live-only, never a fallback.
        _show(null);
      }
    } finally {
      _loading = false;
    }
  }

  void _removeTrial({bool includeDeals = false}) {
    final placement = _placement;
    if (placement != null && (placement.sponsors.any(isPromotionTrial) ||
        (includeDeals && placement.deals.isNotEmpty)))
      _show(includeDeals ? placement.paidOnly : placement.withoutTrial, live: _livePlacement);
  }

  List<Map<String, dynamic>> get _deals {
    if (!campaignFeaturesEnabled) return const [];
    final preview = widget.previewBusiness;
    if (preview != null) {
      // An explicitly labelled private draft illustrates both possible design shapes;
      // it is never a paid or published Local Deal.
      return preview['campaignOffer'] is String &&
          (preview['campaignOffer'] as String).trim().isNotEmpty ? [preview] : const [];
    }
    final placement = _placement;
    return _livePlacement && widget.isActive && _foreground && placement != null &&
        placement.freshAt(_repository.now()) ? placement.deals : const [];
  }

  bool _dealAvailable(Map<String, dynamic> row) => mounted && _deals.any((candidate) =>
      candidate['contactId'] == row['contactId'] && candidate['campaignOffer'] == row['campaignOffer'] &&
      candidate['offerStartsOn'] == row['offerStartsOn'] && candidate['offerEndsOn'] == row['offerEndsOn']);

  void _show(HomeSponsorSnapshot? snapshot, {bool live = false}) {
    _expiry?.cancel();
    _trialExpiry?.cancel();
    final expiresAt = snapshot?.expiresAt;
    final now = _repository.now();
    if (expiresAt != null && !expiresAt.isAfter(now)) snapshot = null;
    final wasLive = _livePlacement;
    _livePlacement = live && snapshot != null;
    setState(() => _placement = snapshot);
    _restartRotation();
    if (_livePlacement != wasLive) _restartViewCheck();
    if (expiresAt != null && snapshot != null) {
      _expiry = Timer(expiresAt.difference(now), () => _show(null));
    }
    final trialEnds = snapshot?.sponsors.where(isPromotionTrial)
        .map(promotionTrialExpiry).whereType<DateTime>().toList() ?? [];
    if (trialEnds.isNotEmpty) {
      trialEnds.sort();
      final remaining = trialEnds.first.difference(now);
      if (remaining <= Duration.zero) {
        _trialExpiry = Timer(Duration.zero, _removeTrial);
      } else {
        _trialExpiry = Timer(remaining, () { _removeTrial(); unawaited(_reload()); });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    _expiry?.cancel();
    _trialExpiry?.cancel();
    _rotation?.cancel();
    _viewTimer?.cancel();
    if (widget.repository == null) _repository.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sponsors = _sponsors;
    final preview = widget.previewBusiness != null;
    final deals = _deals;
    final dealsWidget = deals.isEmpty ? const SizedBox.shrink() :
        LocalDealsRow(deals: deals, preview: preview, isAvailable: _dealAvailable);
    if (sponsors.isEmpty) return dealsWidget;
    final index = _offset % sponsors.length;
    final business = sponsors[index];
    final trial = isPromotionTrial(business);
    final displayOnly = preview || trial;
    final name = business['name'];
    if (name is! String || name.isEmpty) return const SizedBox.shrink();
    final image = decodeSponsorImage(business['homeImage']);
    final visitingCard = image != null && business['showVisitingCard'] == true;
    final wideLayout = sponsors.any((item) =>
        item['showVisitingCard'] == true && item['homeImage'] != null);
    final description = business['description'] as String?;
    final categoryName = (business['categoryName'] as String?)?.trim();
    final phone =
        (business['phoneNumber'] ?? business['secondaryNumber']) as String?;
    final offer = campaignFeaturesEnabled ? business['campaignOffer'] as String? : null;
    final sponsorCard = Container(
      key: _card,
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12, bottom: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF9EB),
        border: Border.all(color: const Color(0xFFE8CF91)),
        borderRadius: BorderRadius.circular(14),
      ),
      padding: wideLayout
          ? const EdgeInsets.symmetric(horizontal: 6, vertical: 4)
          : const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  preview ? 'Sponsored · Private preview' : trial ? 'Trial · Display only' : (visitingCard ? 'Sponsored · Tap to enlarge' : 'Sponsored'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              if (sponsors.length > 1) ...[
                if (!_reduceMotion)
                  IconButton(
                    tooltip: _rotationPaused ? 'Resume rotation' : 'Pause rotation',
                    icon: Icon(_rotationPaused ? Icons.play_arrow : Icons.pause),
                    onPressed: () {
                      setState(() => _rotationPaused = !_rotationPaused);
                      _restartRotation();
                    },
                  ),
                IconButton(
                  tooltip: 'Previous sponsor',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => _moveTo((index - 1) % sponsors.length),
                ),
                Text('${index + 1} / ${sponsors.length}'),
                IconButton(
                  tooltip: 'Next sponsor',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => _moveTo(index + 1),
                ),
              ],
            ],
          ),
          if (offer != null && offer.isNotEmpty)
            Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(offer,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
          if (image != null)
            SponsorCreative(
              name: name,
              category: categoryName,
              image: image,
              visitingCard: visitingCard,
              preview: displayOnly,
              allowPreviewEnlarge: preview,
              height: wideLayout ? 104 : 80,
              onCardVisibilityChanged: _cardVisibilityChanged,
              onCallTap: () => _track(business['bookingId'], 'call'),
              onWhatsAppTap: () => _track(business['bookingId'], 'whatsapp'),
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
                onPressed: displayOnly ? null : () async {
                  _track(business['bookingId'], 'call');
                  var launched = false;
                  try {
                    launched = await launchUrl(Uri(scheme: 'tel', path: phone));
                  } catch (_) {
                    // Some browsers and devices do not have a dialer.
                  }
                  if (!launched && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Could not open the dialer.'),
                      ),
                    );
                  }
                },
              ),
            if (!displayOnly) WhatsAppButton(
              number: business['whatsAppNumber'] as String?,
              onTap: () => _track(business['bookingId'], 'whatsapp'),
            ),
          ],
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sponsorCard,
        if (deals.isNotEmpty) dealsWidget,
      ],
    );
  }
}

/// Independently paid Local Deals; no Home stats. Private draft sample is labelled.
class LocalDealsRow extends StatelessWidget {
  const LocalDealsRow({super.key, required this.deals, this.preview = false, this.isAvailable});
  final List<Map<String, dynamic>> deals;
  final bool preview;
  final bool Function(Map<String, dynamic>)? isAvailable;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Local Deals', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        Text(preview ? 'Private draft sample · not published' : 'Paid local offers', style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 5),
        SizedBox(
          height: 110,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: deals.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final row = deals[i];
              final name = row['name'] as String;
              final image = decodeSponsorImage(row['homeImage']);
              final offer = row['campaignOffer'] as String;
              return SizedBox(
                width: 132,
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => showDialog<void>(context: context, builder: (ctx) =>
                      StreamBuilder<int>(stream: preview ? null : Stream.periodic(const Duration(seconds: 1), (i) => i),
                        builder: (ctx, _) {
                        if (!preview && isAvailable?.call(row) == false) return AlertDialog(
                          title: const Text('Deal no longer available'),
                          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
                        );
                        return AlertDialog(
                        title: Text(name),
                        content: SingleChildScrollView(child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (image != null) Image.memory(image, fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const SizedBox.shrink()),
                            Text(offer, style: Theme.of(ctx).textTheme.titleLarge),
                            if (row['offerStartsOn'] != null && row['offerEndsOn'] != null)
                              Text("${row['offerStartsOn']} to ${row['offerEndsOn']} (PKT)"),
                            if (preview) const Text('Private preview — not a published offer.'),
                          ],
                        )),
                        actions: [
                          if (!preview && (row['phoneNumber'] ?? row['secondaryNumber']) is String)
                            TextButton(onPressed: () async {
                              if (isAvailable?.call(row) == false) return;
                              try { await launchUrl(Uri(scheme: 'tel',
                                path: (row['phoneNumber'] ?? row['secondaryNumber']) as String)); } catch (_) {}
                            }, child: const Text('Call')),
                          if (!preview) WhatsAppButton(number: row['whatsAppNumber'] as String?),
                          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
                        ],
                      );
                      })),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (image != null)
                            SizedBox(height: 39, child: Image.memory(image, fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const Icon(Icons.storefront_outlined)))
                          else const Icon(Icons.local_offer_outlined, size: 30),
                          const SizedBox(height: 4),
                          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12)),
                          Text(offer, maxLines: 2, overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
