import '../community_services/community_services_scope.dart';
import '../community_services/service_contact_card.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/constants/app_colors.dart';
import '../../core/responsive/layout_breakpoints.dart';
import '../../shared/widgets/header_top_app_bar.dart';
import '../auth/admin_login.dart';
import '../contacts/contacts_screen.dart';
import '../gym/gym_timing_screen.dart';
import '../help/help_screen.dart';
import '../namaztiming/prayer_times_screen.dart';
import '../privacy/privacy_policy_screen.dart';
import '../promotions/campaign_features.dart';
import '../promotions/sponsor_preview_screen.dart';
import '../updates/official_updates_screen.dart';

class MoreSectionItem {
  final String title;
  final IconData icon;
  final Widget destination;

  const MoreSectionItem({
    required this.title,
    required this.icon,
    required this.destination,
  });
}

class MoreScreen extends StatelessWidget {
  final bool showBackButton;
  final bool websiteLayout;

  const MoreScreen({
    super.key,
    this.showBackButton = false,
    this.websiteLayout = false,
  });

  List<MoreSectionItem> _sections(BuildContext context) => [
    MoreSectionItem(
      title: 'Namaz Timing',
      icon: Icons.nights_stay_outlined,
      destination: PrayerTimesScreen(showBackButton: true),
    ),
    MoreSectionItem(
      title: 'Contacts',
      icon: Icons.contacts_outlined,
      destination: ContactsScreen(showBackButton: true),
    ),
    if (CommunityServicesScope.section(context, 'gym')?.status != 'hidden')
      MoreSectionItem(
        title:
            CommunityServicesScope.section(context, 'gym')?.status ==
                'temporarily_closed'
            ? 'Gym · Closed'
            : 'GYM Timing',
        icon: Icons.fitness_center,
        destination: GymTimingScreen(showBackButton: true),
      ),
    for (final section in CommunityServicesScope.custom(context))
      MoreSectionItem(
        title: section.title,
        icon: Icons.info_outline,
        destination: CommunitySectionScreen(sectionKey: section.key),
      ),
    if (CommunityServicesScope.officialUpdatesVisible(context))
      MoreSectionItem(
      title: 'Official Updates',
      icon: Icons.campaign_outlined,
      destination: OfficialUpdatesScreen(showBackButton: true),
    ),
    MoreSectionItem(
      title: 'Help & Support',
      icon: Icons.help_outline,
      destination: HelpScreen(showBackButton: true),
    ),
    MoreSectionItem(
      title: 'Privacy Policy',
      icon: Icons.shield_outlined,
      destination: PrivacyPolicyScreen(showBackButton: true),
    ),
    MoreSectionItem(
      title: 'Admin Login',
      icon: Icons.admin_panel_settings_outlined,
      destination: AdminLoginScreen(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final sections = _sections(context);

    if (websiteLayout) {
      return ColoredBox(
        color: AppColors.surfaceLight,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            LayoutBreakpoints.pagePadding(MediaQuery.sizeOf(context).width),
            MediaQuery.sizeOf(context).width < 600 ? 16 : 28,
            LayoutBreakpoints.pagePadding(MediaQuery.sizeOf(context).width),
            40,
          ),
          children: [
            Text(
              'More services',
              style: TextStyle(
                fontSize: MediaQuery.sizeOf(context).width < 600 ? 22 : 28,
                fontWeight: FontWeight.w800,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Additional community tools and account access.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 14),
            ),
            const SizedBox(height: 24),
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = LayoutBreakpoints.gridColumns(
                  constraints.maxWidth,
                  wideColumns: 3,
                  twoColumnMin: 520,
                );
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: sections.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    mainAxisExtent: cols == 1 ? 88 : 96,
                  ),
                  itemBuilder: (context, index) {
                    final item = sections[index];
                    return _MoreTile(
                      item: item,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => item.destination),
                      ),
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 24),
            const AppBuildLabel(),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceLight,
      appBar: buildHeaderTopAppBar(context, showBackButton: showBackButton),
      body: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        itemCount: sections.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (context, index) {
          if (index == sections.length) {
            return Column(
              children: [
                // Client preview codes are only needed in the native app.
                // Web clients open their private link directly.
                if (!kIsWeb && campaignFeaturesEnabled)
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SponsorPreviewScreen(),
                      ),
                    ),
                    child: const Text('Enter sponsor preview code'),
                  ),
                const AppBuildLabel(),
              ],
            );
          }
          final item = sections[index];
          return InkWell(
            onTap: () {
              Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => item.destination));
            },
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(15),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.lightPinkPill,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      item.icon,
                      size: 22,
                      color: AppColors.brandMagenta,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF4A5568),
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: Color(0xFFA0AEC0),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Reads built package metadata rather than duplicating pubspec version text.
class AppBuildLabel extends StatefulWidget {
  const AppBuildLabel({super.key});

  @override
  State<AppBuildLabel> createState() => _AppBuildLabelState();
}

class _AppBuildLabelState extends State<AppBuildLabel> {
  late final Future<PackageInfo> _package = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: _package,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final info = snapshot.data;
        // A blocked/missing version.json on web must not show a stale value.
        final label =
            info == null ||
                info.version.trim().isEmpty ||
                info.buildNumber.trim().isEmpty
            ? 'App version unavailable'
            : 'Version ${info.version} (build ${info.buildNumber})';
        return Center(
          child: SelectableText(
            label,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        );
      },
    );
  }
}

class _MoreTile extends StatelessWidget {
  final MoreSectionItem item;
  final VoidCallback onTap;

  const _MoreTile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.surfaceMuted),
          ),
          child: Row(
            children: [
              Icon(item.icon, size: 18, color: AppColors.primaryPurple),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textDark,
                  ),
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                size: 14,
                color: AppColors.textSubtle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
