import 'shuttle_tracking_demo.dart';
import '../community_services/community_services_scope.dart';
import '../community_services/service_contact_card.dart';
import '../community_services/contact_actions.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/constants/app_assets.dart';
import '../../core/constants/app_colors.dart';
import '../../core/network/api_client.dart';
import '../../core/responsive/layout_breakpoints.dart';
import '../../data/models/contact_model.dart';
import '../../data/models/shuttle_route_model.dart';
import '../../data/repositories/contacts_repository.dart';
import '../../data/repositories/shuttle_repository.dart';
import '../../data/repositories/promotions_repository.dart';
import '../promotions/whatsapp_button.dart';
import '../../shared/widgets/async_state_views.dart';
import '../../shared/widgets/header_top_app_bar.dart';

class ShuttleServiceScreen extends StatefulWidget {
  final bool showBackButton;

  const ShuttleServiceScreen({super.key, this.showBackButton = false});

  @override
  State<ShuttleServiceScreen> createState() => _ShuttleServiceScreenState();
}

class _ShuttleServiceScreenState extends State<ShuttleServiceScreen> {
  final ShuttleRepository _repository = ShuttleRepository();
  final ContactsRepository _contactsRepository = ContactsRepository();
  List<ShuttleRoute> _routes = const [];
  List<CommunityContact> _supportContacts = const [];
  String? _activeRouteId;
  bool _loading = true;
  String? _error;
  Timer? _clock;
  final ScrollController _listController = ScrollController();

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _listController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final routes = await _repository.fetchRoutes();
      List<CommunityContact> contacts = const [];
      try {
        contacts = await _contactsRepository.fetchContacts(
            category: ContactCategory.shuttle);
      } on ApiException {
        // The timetable is still useful without the support number.
      }
      if (!mounted) return;
      setState(() {
        _routes = routes;
        _supportContacts = contacts;
        _activeRouteId = routes.any((r) => r.id == _activeRouteId)
            ? _activeRouteId
            : (routes.isEmpty ? null : routes.first.id);
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToNext());
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  ShuttleRoute? get _activeRoute {
    for (final route in _routes) {
      if (route.id == _activeRouteId) return route;
    }
    return null;
  }

  ShuttleScheduleSnapshot? get _schedule {
    final route = _activeRoute;
    return route == null ? null : ShuttleScheduleSnapshot.compute(route);
  }

  void _selectRoute(String routeId) {
    setState(() => _activeRouteId = routeId);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToNext());
  }

  void _scrollToNext() {
    if (!_listController.hasClients) return;
    final snapshot = _schedule;
    if (snapshot == null) return;
    final next = snapshot.nextDeparture;
    if (next == null) return;
    final index = snapshot.route.departures.indexWhere((d) => d.id == next.id);
    if (index < 0) return;
    const rowHeight = 64.0;
    final offset = (index * rowHeight).clamp(
      0.0,
      _listController.position.maxScrollExtent,
    );
    _listController.animateTo(
      offset,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final website = LayoutBreakpoints.useWebsiteLayout(context);
    final shuttle = CommunityServicesScope.section(context, 'shuttle');
    final rides = CommunityServicesScope.section(context, 'local_rides');
    return Scaffold(
      backgroundColor: AppColors.backgroundWhite,
      appBar: buildHeaderTopAppBar(context, showBackButton: widget.showBackButton),
      body: RefreshIndicator(
        onRefresh: _load,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            LayoutBreakpoints.pagePadding(MediaQuery.sizeOf(context).width),
            website && MediaQuery.sizeOf(context).width >= 720 ? 24 : 16,
            LayoutBreakpoints.pagePadding(MediaQuery.sizeOf(context).width),
            16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (website && MediaQuery.sizeOf(context).width >= 800) ...[
                const Text(
                  'Shuttle service',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textDark,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Route departures and next bus times for the community.',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 20),
              ],
              _buildHeading(),
              if (shuttleTrackingDemoEnabled) ...[
                const SizedBox(height: 12),
                const ShuttleTrackingDemo(),
              ],
              const SizedBox(height: 24),
              ..._buildContent(),
              const SizedBox(height: 12),
              if (shuttle != null && shuttle.contacts.isNotEmpty)
                ServiceContactCard(
                  title: 'Shuttle Support',
                  callLabel: 'Call Shuttle / Maintenance',
                  contacts: shuttle.contacts,
                )
              else if (shuttle?.status != 'hidden')
                for (final contact in _supportContacts)
                  if (phoneCallUri(contact.phoneNumber) != null)
                    _SupportCard(contact: contact),
              if (rides != null && rides.status == 'open')
                ServiceContactCard(
                  title: 'Local Ride Options',
                  description: 'Independent ride options, not part of the community shuttle.',
                  contacts: rides.contacts,
                ),
              if (rides != null && rides.status == 'open' &&
                  rides.featuredCategoryCode != null)
                _SponsoredRides(
                  key: ValueKey(rides.featuredCategoryCode),
                  category: rides.featuredCategoryCode!,
                ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildContent() {
    if (_loading && _routes.isEmpty) {
      return const [LoadingStateView(message: 'Loading shuttle timings…')];
    }
    if (_error != null && _routes.isEmpty) {
      return [ErrorStateView(message: _error!, onRetry: _load)];
    }
    final snapshot = _schedule;
    if (snapshot == null) {
      return const [
        EmptyStateView(
          icon: Icons.directions_bus_outlined,
          title: 'No shuttle routes yet',
          message: 'The community office has not published shuttle timings.',
        ),
      ];
    }
    final route = snapshot.route;

    return [
            if (_routes.length > 1) ...[
              _RouteToggle(
                routes: _routes,
                activeRoute: route.id,
                onSelect: _selectRoute,
              ),
              const SizedBox(height: 20),
            ],
            if (route.departures.isEmpty)
              const EmptyStateView(
                icon: Icons.schedule_outlined,
                title: 'No departures listed',
                message: 'Timings for this route will appear once published.',
              )
            else ...[
            _NextTripCard(snapshot: snapshot),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    route.directionLabel,
                    style: const TextStyle(
                      color: AppColors.textDark,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '${route.departures.length} trips today',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF4F7F8),
                borderRadius: BorderRadius.circular(24),
              ),
              padding: const EdgeInsets.all(12),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(10),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                height: 420,
                child: ListView.separated(
                  controller: _listController,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: route.departures.length,
                  separatorBuilder: (_, _) => const Divider(
                    height: 1,
                    thickness: 1,
                    color: Color(0xFFF3F4F6),
                  ),
                  itemBuilder: (context, index) {
                    final item = route.departures[index];
                    return _DepartureRow(
                      departure: item,
                      status: snapshot.statusFor(item),
                    );
                  },
                ),
              ),
            ),
            ],
            const SizedBox(height: 24),
            const _TravelNoticeCard(),
            if (route.departures.isNotEmpty) ...[
              const SizedBox(height: 16),
              _RouteSummaryCard(route: route),
            ],
    ];
  }

  Widget _buildHeading() {
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
            Text(
              'Shuttle Service Timing',
              style: TextStyle(
                color: AppColors.textDark,
                fontSize: narrow ? 22 : 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'Official departure times for the community shuttle. The next trip is highlighted automatically.',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 13,
                height: 1.4,
              ),
            ),
      ],
    );
  }
}

class _RouteToggle extends StatelessWidget {
  final List<ShuttleRoute> routes;
  final String activeRoute;
  final ValueChanged<String> onSelect;

  const _RouteToggle({
    required this.routes,
    required this.activeRoute,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: const Color(0x1F898989),
        borderRadius: BorderRadius.circular(9999),
      ),
      child: Row(
        children: [
          for (final route in routes)
            _ToggleTab(
              label: route.toggleLabel,
              selected: activeRoute == route.id,
              onTap: () => onSelect(route.id),
            ),
        ],
      ),
    );
  }
}

class _ToggleTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ToggleTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9999),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: selected ? AppColors.primaryPurple : Colors.transparent,
            borderRadius: BorderRadius.circular(9999),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withAlpha(20),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : AppColors.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}

class _NextTripCard extends StatelessWidget {
  final ShuttleScheduleSnapshot snapshot;

  const _NextTripCard({required this.snapshot});

  @override
  Widget build(BuildContext context) {
    final next = snapshot.nextDeparture;
    if (next == null) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF7C3AED), Color(0xFFA855F7)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            snapshot.isTomorrow ? 'First trip tomorrow' : 'Next shuttle',
            style: const TextStyle(
              color: Color(0xFFF2EBFF),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            next.time,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            snapshot.route.directionLabel,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            snapshot.nextCountdownLabel(),
            style: const TextStyle(
              color: Color(0xFFF8F8FF),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _DepartureRow extends StatelessWidget {
  final ShuttleDeparture departure;
  final ShuttleTripStatus status;

  const _DepartureRow({
    required this.departure,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final isNext = status == ShuttleTripStatus.next;
    final isDeparted = status == ShuttleTripStatus.departed;
    final label = switch (status) {
      ShuttleTripStatus.departed => 'Departed',
      ShuttleTripStatus.next => 'Next',
      ShuttleTripStatus.upcoming => 'Upcoming',
    };

    return Container(
      color: isNext ? const Color(0xFFF3E8FF) : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 108,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isNext ? AppColors.primaryPurple : AppColors.lightPurpleBg,
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Text(
              departure.time,
              style: TextStyle(
                color: isNext
                    ? Colors.white
                    : isDeparted
                        ? AppColors.textSubtle
                        : AppColors.primaryPurple,
                fontSize: 13,
                fontWeight: FontWeight.bold,
                decoration: isDeparted ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: isNext ? AppColors.primaryPurple : AppColors.textMuted,
                fontSize: 13,
                fontWeight: isNext ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          if (isNext)
            const Icon(Icons.directions_bus_filled, color: AppColors.primaryPurple, size: 20),
        ],
      ),
    );
  }
}

class _SupportCard extends StatelessWidget {
  final CommunityContact contact;

  const _SupportCard({required this.contact});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(contact.name, style: Theme.of(context).textTheme.titleMedium),
            CallContactButton(number: contact.phoneNumber, label: 'Call Shuttle / Maintenance'),
          ],
        ),
      ),
    );
  }
}

class _TravelNoticeCard extends StatelessWidget {
  const _TravelNoticeCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.lightPinkPill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Image.asset(AppAssets.travelIcon, width: 24, height: 24),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Travel Notice',
                  style: TextStyle(
                    color: AppColors.brandMagenta,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Allow extra time during morning peak (08:00–10:00). Rain and gate traffic can delay the shuttle.',
                  style: TextStyle(
                    color: AppColors.textBody,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RouteSummaryCard extends StatelessWidget {
  final ShuttleRoute route;

  const _RouteSummaryCard({required this.route});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        height: 168,
        width: double.infinity,
        decoration: const BoxDecoration(
          image: DecorationImage(
            image: AssetImage(AppAssets.serviceMapPreview),
            fit: BoxFit.cover,
          ),
        ),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x997C3AED), Color(0xE67C3AED)],
            ),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Row(
                children: [
                  Image.asset(
                    AppAssets.mapIcon,
                    width: 14,
                    height: 14,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Community shuttle route',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${route.origin}  ↔  ${route.destination}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'First ${route.departures.first.time} · Last ${route.departures.last.time}',
                style: const TextStyle(
                  color: Color(0xFFF2EBFF),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// Show only paid directory entries in the category selected by an admin.
/// This is separate from the official shuttle and independent ride contacts.
class _SponsoredRides extends StatefulWidget {
  const _SponsoredRides({super.key, required this.category});
  final String category;

  @override
  State<_SponsoredRides> createState() => _SponsoredRidesState();
}

class _SponsoredRidesState extends State<_SponsoredRides> {
  final _api = ApiClient();
  late Future<List<CommunityContact>> _contacts;

  @override
  void initState() {
    super.initState();
    _contacts = _load();
  }

  Future<List<CommunityContact>> _load() async {
    try {
      final placement = await PromotionsRepository(api: _api).active();
      if (placement.featured.isEmpty || !mounted) return const [];
      final eligible = await ContactsRepository(client: _api)
          .fetchContacts(category: widget.category);
      return eligible.where((contact) => placement.featured.contains(contact.id)).toList();
    } on ApiException {
      return const [];
    }
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<CommunityContact>>(
    future: _contacts,
    builder: (context, snapshot) {
      final contacts = snapshot.data ?? const [];
      if (contacts.isEmpty) return const SizedBox.shrink();
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sponsored local rides', style: Theme.of(context).textTheme.titleMedium),
              const Text('Paid listings, not part of the community shuttle.'),
              for (final contact in contacts) ...[
                const Divider(),
                Text(contact.name),
                Wrap(
                  spacing: 8,
                  children: [
                    CallContactButton(number: contact.phoneNumber),
                    WhatsAppButton(number: contact.whatsAppNumber),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
