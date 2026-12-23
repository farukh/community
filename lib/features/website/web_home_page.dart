import 'package:flutter/material.dart';

import '../../data/repositories/promotions_repository.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_strings.dart';
import '../../core/responsive/layout_breakpoints.dart';
import '../assistant/assistant_screen.dart';
import '../community_services/community_services_scope.dart';
import '../daily_utilities/daily_utilities.dart';
import '../community_services/service_contact_card.dart';
import '../contacts/contacts_screen.dart';
import '../gym/gym_timing_screen.dart';
import '../namaztiming/prayer_times_screen.dart';
import '../promotions/home_sponsor.dart';
import '../shuttle/shuttle_service_screen.dart';
import '../updates/official_updates_screen.dart';
import '../water/water_supply_screen.dart';
import '../water/water_timing_screen.dart';

class _ServiceTile {
  const _ServiceTile(
    this.title,
    this.subtitle,
    this.icon,
    this.accent,
    this.open,
  );
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback open;
}

/// The resident landing page. Critical shortcuts stay ahead of sponsored content.
class WebHomePage extends StatelessWidget {
  const WebHomePage({
    super.key,
    this.onNavigateToTab,
    this.promotionsRepository,
    this.isActive = true,
  });

  final void Function(int index)? onNavigateToTab;
  final PromotionsRepository? promotionsRepository;
  final bool isActive;

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  void _shortcut(BuildContext context, int index, Widget page) {
    final navigate = onNavigateToTab;
    if (navigate != null) {
      navigate(index);
    } else {
      _open(context, page);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gym = CommunityServicesScope.section(context, 'gym');
    final priority = [
      _ServiceTile(
        'Water Supply',
        'Monthly supply calendar by block',
        Icons.water_drop_outlined,
        AppColors.waterDeepBlue,
        () => _shortcut(
          context,
          2,
          const WaterSupplyScreen(showBackButton: true),
        ),
      ),
      _ServiceTile(
        'Emergency Contacts',
        'Find urgent and essential numbers',
        Icons.emergency_outlined,
        AppColors.fireDarkRed,
        () => _open(context, const ContactsScreen(showBackButton: true)),
      ),
    ];
    final services = [
      _ServiceTile(
        'Water Filtration',
        'Filtration plant hours',
        Icons.water_outlined,
        AppColors.waterDarkGreen,
        () => _shortcut(
          context,
          1,
          const WaterTimingScreen(showBackButton: true),
        ),
      ),
      _ServiceTile(
        'Shuttle Service',
        'Routes and departure times',
        Icons.directions_bus_outlined,
        AppColors.waterOpenText,
        () => _shortcut(
          context,
          3,
          const ShuttleServiceScreen(showBackButton: true),
        ),
      ),
      _ServiceTile(
        'Namaz Timing',
        'Daily prayer times',
        Icons.mosque_outlined,
        AppColors.primaryPurple,
        () => _open(context, const PrayerTimesScreen(showBackButton: true)),
      ),
      if (gym?.status != 'hidden')
        _ServiceTile(
          'Gym Timing',
          gym?.status == 'temporarily_closed'
              ? 'Temporarily closed'
              : 'Gym session hours',
          Icons.fitness_center_outlined,
          AppColors.gymPurple,
          () => _open(context, const GymTimingScreen(showBackButton: true)),
        ),
      if (CommunityServicesScope.officialUpdatesVisible(context))
        _ServiceTile(
        'Official Updates',
        'Community notices',
        Icons.campaign_outlined,
        AppColors.noticeGoldText,
        () => _open(context, const OfficialUpdatesScreen(showBackButton: true)),
      ),
      for (final section in CommunityServicesScope.custom(context))
        _ServiceTile(
          section.title,
          section.status == 'temporarily_closed'
              ? 'Temporarily closed'
              : (section.hours ?? 'View service details'),
          Icons.info_outline,
          AppColors.primaryPurple,
          () => _open(context, CommunitySectionScreen(sectionKey: section.key)),
        ),
    ];

    final maxWidth = LayoutBreakpoints.contentMaxWidth(context);
    final width = LayoutBreakpoints.widthOf(context);
    final pad = LayoutBreakpoints.pagePadding(width);
    final isCompact = width < 600;

    return ColoredBox(
      color: AppColors.surfaceLight,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: _HeroBanner(
              maxWidth: maxWidth,
              pad: pad,
              compact: isCompact,
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, 16, pad, 32),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Community services',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _ServiceRows(tiles: priority, maxColumns: 2),
                      const SizedBox(height: 8),
                      HomeSponsor(
                        repository: promotionsRepository,
                        isActive: isActive,
                      ),
                      DailyUtilitiesTicker(isActive: isActive),
                      if (askNeighborHubEnabled) const AskNeighborHubEntry(),
                      _ServiceRows(tiles: services, maxColumns: 3),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    required this.maxWidth,
    required this.pad,
    required this.compact,
  });

  final double maxWidth;
  final double pad;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4C1D95), AppColors.brandMagenta],
        ),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: pad,
        vertical: compact ? 14 : 26,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.appName,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 24 : 34,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  AppStrings.appTagline,
                  style: TextStyle(color: Colors.white, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ServiceRows extends StatelessWidget {
  const _ServiceRows({required this.tiles, required this.maxColumns});
  final List<_ServiceTile> tiles;
  final int maxColumns;

  @override
  Widget build(BuildContext context) {
    const gap = 8.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final available = constraints.maxWidth;
        final columns = ((available + gap) / (280 * scale + gap)).floor().clamp(
          1,
          maxColumns,
        );
        final tileWidth = (available - gap * (columns - 1)) / columns;

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tile in tiles)
              SizedBox(
                width: tileWidth,
                child: _ServiceCard(tile: tile),
              ),
          ],
        );
      },
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({required this.tile});
  final _ServiceTile tile;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(12));
    return Material(
      color: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: AppColors.surfaceMuted),
      ),
      child: InkWell(
        onTap: tile.open,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: tile.accent.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: Icon(tile.icon, color: tile.accent, size: 21),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tile.title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tile.subtitle,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.25,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                const Icon(
                  Icons.chevron_right,
                  color: AppColors.textMuted,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
