import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../data/repositories/promotions_repository.dart';
import '../../shared/widgets/header_top_app_bar.dart';
import '../assistant/assistant_screen.dart';
import '../community_services/community_services_scope.dart';
import '../daily_utilities/daily_utilities.dart';
import '../community_services/service_contact_card.dart';
import '../contacts/contacts_screen.dart';
import '../gym/gym_timing_screen.dart';
import '../namaztiming/prayer_times_screen.dart';
import '../promotions/home_sponsor.dart';
import '../promotions/campaign_features.dart';
import '../promotions/sponsor_preview_screen.dart';
import '../shuttle/shuttle_service_screen.dart';
import '../updates/official_updates_screen.dart';
import '../water/water_supply_screen.dart';
import '../water/water_timing_screen.dart';

class HomeScreen extends StatelessWidget {
  final void Function(int index)? onNavigateToTab;
  final PromotionsRepository? promotionsRepository;
  final bool isActive;
  final Map<String, dynamic>? previewBusiness;

  const HomeScreen({
    super.key,
    this.onNavigateToTab,
    this.promotionsRepository,
    this.isActive = true,
    this.previewBusiness,
  });

  void _open(BuildContext context, Widget page, {int? tab}) {
    if (previewBusiness != null) return;
    if (tab != null && onNavigateToTab != null) {
      onNavigateToTab!(tab);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final gym = CommunityServicesScope.section(context, 'gym');
    return Scaffold(
      backgroundColor: AppColors.surfaceLight,
      appBar: previewBusiness == null ? buildHeaderTopAppBar(context)
          : AppBar(title: const Text('NeighborHub preview')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
            children: [
              if (previewBusiness == null) DailyUtilitiesTicker(isActive: isActive),
              if (previewBusiness != null) const Card(child: Padding(
                padding: EdgeInsets.all(12), child: Text('PRIVATE PREVIEW — design only. Not live, paid or reserved. Contact actions disabled.'))),
              Text(
                'Community Services',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: AppColors.textDark,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Schedules, essential contacts, and local updates.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 14),
              ),
              const SizedBox(height: 6),
              const SizedBox(height: 8),
              _ServiceRow(
                title: 'Water Supply',
                summary: 'Check your block’s supply calendar',
                icon: Icons.water_drop_outlined,
                accent: AppColors.waterDeepBlue,
                background: const Color(0xFFEAF5FF),
                onTap: () => _open(
                  context,
                  const WaterSupplyScreen(showBackButton: true),
                  tab: 2,
                ),
              ),
              _ServiceRow(
                title: 'Emergency Contacts',
                summary: 'Medical, fire, and security numbers',
                icon: Icons.emergency_outlined,
                accent: const Color(0xFF9D2343),
                background: const Color(0xFFFFF0F4),
                onTap: () =>
                    _open(context, const ContactsScreen(showBackButton: true)),
              ),
              HomeSponsor(repository: promotionsRepository, isActive: isActive,
                previewBusiness: previewBusiness),
              if (previewBusiness == null && askNeighborHubEnabled) const AskNeighborHubEntry(),
              const SizedBox(height: 12),
              Text(
                'Daily services',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.textDark,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              _ServiceRow(
                title: 'Water Filtration',
                summary: 'Plant hours & water test readings',
                icon: Icons.water_outlined,
                accent: AppColors.waterDarkGreen,
                onTap: () => _open(
                  context,
                  const WaterTimingScreen(showBackButton: true),
                  tab: 1,
                ),
              ),
              _ServiceRow(
                title: 'Shuttle Service',
                summary: 'Routes and departure times',
                icon: Icons.directions_bus_outlined,
                accent: const Color(0xFF0B6662),
                onTap: () => _open(
                  context,
                  const ShuttleServiceScreen(showBackButton: true),
                  tab: 3,
                ),
              ),
              _ServiceRow(
                title: 'Namaz Timing',
                summary: 'Daily prayer schedule',
                icon: Icons.nights_stay_outlined,
                accent: AppColors.prayerNavy,
                onTap: () => _open(
                  context,
                  const PrayerTimesScreen(showBackButton: true),
                ),
              ),
              if (gym?.status != 'hidden')
                _ServiceRow(
                  title: 'Gym Timing',
                  summary: gym?.status == 'temporarily_closed'
                      ? 'Temporarily closed'
                      : 'Session hours',
                  icon: Icons.fitness_center,
                  accent: const Color(0xFF5D3DAA),
                  onTap: () => _open(
                    context,
                    const GymTimingScreen(showBackButton: true),
                  ),
                ),
              if (CommunityServicesScope.officialUpdatesVisible(context))
                _ServiceRow(
                title: 'Official Updates',
                summary: 'Notices from the community office',
                icon: Icons.campaign_outlined,
                accent: const Color(0xFF74530B),
                onTap: () => _open(
                  context,
                  const OfficialUpdatesScreen(showBackButton: true),
                ),
              ),
              if (previewBusiness == null && campaignFeaturesEnabled)
                TextButton(onPressed: () => _open(context, const SponsorPreviewScreen()),
                  child: const Text('Open sponsor preview code')),
              for (final section in CommunityServicesScope.custom(context))
                _ServiceRow(
                  title: section.title,
                  summary: section.status == 'temporarily_closed'
                      ? 'Temporarily closed'
                      : 'View service details',
                  icon: Icons.info_outline,
                  accent: const Color(0xFF5D3DAA),
                  onTap: () => _open(
                    context,
                    CommunitySectionScreen(sectionKey: section.key),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServiceRow extends StatelessWidget {
  const _ServiceRow({
    required this.title,
    required this.summary,
    required this.icon,
    required this.accent,
    required this.onTap,
    this.background = Colors.white,
  });

  final String title;
  final String summary;
  final IconData icon;
  final Color accent;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: Color(0xFFE1E6EC)),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: background,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withAlpha(22),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: accent, size: 21),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: AppColors.textDark,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        summary,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, color: accent, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
