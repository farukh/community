import '../community_services/community_services_scope.dart';
import '../community_services/service_contact_card.dart';

import 'package:flutter/material.dart';

import 'package:community/features/auth/admin_login.dart';
import 'package:community/features/contacts/contacts_screen.dart';
import 'package:community/features/gym/gym_timing_screen.dart';
import 'package:community/features/help/help_screen.dart';
import 'package:community/features/namaztiming/prayer_times_screen.dart';
import 'package:community/features/privacy/privacy_policy_screen.dart';
import 'package:community/features/updates/official_updates_screen.dart';

/// Top-level website tabs mapped to [MainShellScreen] indexes.
class WebsitePrimaryTab {
  final String label;
  final int shellIndex;
  final IconData icon;

  const WebsitePrimaryTab({
    required this.label,
    required this.shellIndex,
    required this.icon,
  });
}

const List<WebsitePrimaryTab> kWebsitePrimaryTabs = [
  WebsitePrimaryTab(label: 'Home', shellIndex: 0, icon: Icons.home_outlined),
  WebsitePrimaryTab(
    label: 'Water Timing',
    shellIndex: 1,
    icon: Icons.water_outlined,
  ),
  WebsitePrimaryTab(
    label: 'Water Supply',
    shellIndex: 2,
    icon: Icons.water_drop_outlined,
  ),
  WebsitePrimaryTab(
    label: 'Shuttle',
    shellIndex: 3,
    icon: Icons.directions_bus_outlined,
  ),
];

class WebsiteMoreLink {
  final String label;
  final IconData icon;
  final WidgetBuilder builder;

  const WebsiteMoreLink({
    required this.label,
    required this.icon,
    required this.builder,
  });
}

List<WebsiteMoreLink> websiteMoreLinks(BuildContext context) => [
  WebsiteMoreLink(
    label: 'Namaz Timing',
    icon: Icons.nights_stay_outlined,
    builder: (_) => const PrayerTimesScreen(showBackButton: true),
  ),
  WebsiteMoreLink(
    label: 'Contacts',
    icon: Icons.contacts_outlined,
    builder: (_) => const ContactsScreen(showBackButton: true),
  ),
  if (CommunityServicesScope.section(context, 'gym')?.status != 'hidden')
    WebsiteMoreLink(
      label:
          CommunityServicesScope.section(context, 'gym')?.status ==
              'temporarily_closed'
          ? 'Gym · Closed'
          : 'Gym Timing',
      icon: Icons.fitness_center,
      builder: (_) => const GymTimingScreen(showBackButton: true),
    ),
  for (final section in CommunityServicesScope.custom(context))
    WebsiteMoreLink(
      label: section.title,
      icon: Icons.info_outline,
      builder: (_) => CommunitySectionScreen(sectionKey: section.key),
    ),
  if (CommunityServicesScope.officialUpdatesVisible(context))
    WebsiteMoreLink(
    label: 'Official Updates',
    icon: Icons.campaign_outlined,
    builder: (_) => const OfficialUpdatesScreen(showBackButton: true),
  ),
  WebsiteMoreLink(
    label: 'Help & Support',
    icon: Icons.help_outline,
    builder: (_) => const HelpScreen(showBackButton: true),
  ),
  WebsiteMoreLink(
    label: 'Privacy Policy',
    icon: Icons.shield_outlined,
    builder: (_) => const PrivacyPolicyScreen(showBackButton: true),
  ),
  WebsiteMoreLink(
    label: 'Admin Login',
    icon: Icons.admin_panel_settings_outlined,
    builder: (_) => const AdminLoginScreen(),
  ),
];
