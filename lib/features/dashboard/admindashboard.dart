import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/network/api_client.dart';
import 'screens/admin_operator_screen.dart';
import 'screens/admin_filtration_screen.dart';
import '../../core/responsive/layout_breakpoints.dart';
import '../../core/services/auth_service.dart';
import '../../shared/widgets/header_top_app_bar.dart';
import '../auth/admin_login.dart';
import 'screens/admin_contacts_screen.dart';
import 'screens/admin_daily_utilities_screen.dart';
import 'screens/admin_community_services_screen.dart';
import 'screens/admin_gym_screen.dart';
import 'screens/admin_hospitals_screen.dart';
import 'screens/admin_notifications_screen.dart';
import 'screens/admin_official_updates_screen.dart';
import 'screens/admin_prayer_times_screen.dart';
import 'screens/admin_promotions_screen.dart';
import 'screens/admin_shuttle_screen.dart';
import 'screens/admin_water_schedule_screen.dart';
import 'screens/admin_water_supply_screen.dart';

class AdminDashboard extends StatefulWidget {
  final bool showBackButton;
  const AdminDashboard({super.key, this.showBackButton = true});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  final AuthService _authService = AuthService();
  bool _checkingSession = true;
  String _role = "";
  String _scope = "";

  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    final valid = await _authService.hasValidSession();
    if (!mounted) return;
    if (!valid) {
      _goToLogin('Your session has expired. Please sign in again.');
      return;
    }
    try {
      final account = await ApiClient().get('/api/admin/operator-accounts/me', auth: true) as Map;
      if (!mounted) return;
      setState(() { _role = account['role'] as String; _scope = account['scope'] as String; _checkingSession = false; });
    } catch (_) {
      if (mounted) _goToLogin('Unable to verify your account access. Please sign in again.');
    }
  }

  void _goToLogin(String? message) {
    if (message != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const AdminLoginScreen()),
      (route) => route.isFirst,
    );
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will need to sign in again to make changes.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _authService.logout();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  List<_DashboardSection> get _allSections => [
        _DashboardSection(
          title: 'Schedules',
          tiles: [
            _DashboardTileData(
              icon: Icons.water_drop_outlined,
              label: 'Water Timing',
              subtitle: 'Daily supply windows',
              color: const Color(0xFF0878C9),
              onTap: () => _open(const AdminWaterScheduleScreen()),
            ),
            _DashboardTileData(
              icon: Icons.calendar_month_outlined,
              label: 'Water Supply',
              subtitle: 'Monthly block calendar',
              color: const Color(0xFF119C6B),
              onTap: () => _open(AdminWaterSupplyScreen(assignedSociety: _role == "WaterOperator" ? _scope : null, canManageReminders: _role == "Admin")),
            ),
            _DashboardTileData(
              icon: Icons.mosque_outlined,
              label: 'Namaz Timing',
              subtitle: 'Prayer schedule',
              color: AppColors.primaryPurple,
              onTap: () => _open(const AdminPrayerTimesScreen()),
            ),
            _DashboardTileData(
              icon: Icons.directions_bus_outlined,
              label: 'Shuttle',
              subtitle: 'Routes & timings',
              color: const Color(0xFFA855F7),
              onTap: () => _open(const AdminShuttleScreen()),
            ),
            _DashboardTileData(
              icon: Icons.fitness_center_outlined,
              label: 'Gym Timing',
              subtitle: 'Open hours',
              color: AppColors.gymPurple,
              onTap: () => _open(const AdminGymScreen()),
            ),
          ],
        ),
        _DashboardSection(
          title: 'Operations',
          tiles: [
            _DashboardTileData(icon: Icons.science_outlined, label: 'Filtration readings', subtitle: 'Record and publish test results', color: AppColors.primaryPurple, onTap: () => _open(AdminFiltrationScreen(canPublishLab: _role != 'FiltrationOperator'))),
            _DashboardTileData(icon: Icons.manage_accounts_outlined, label: 'Operator accounts', subtitle: 'Create, reset or revoke access', color: AppColors.primaryPurple, onTap: () => _open(const AdminOperatorScreen())),
          ],
        ),
        _DashboardSection(
          title: 'Directory',
          tiles: [
            _DashboardTileData(
              icon: Icons.local_gas_station_outlined,
              label: 'Daily Utilities',
              subtitle: 'Fuel rates and pollen',
              color: const Color(0xFF23634D),
              onTap: () => _open(const AdminDailyUtilitiesScreen()),
            ),
            _DashboardTileData(
              icon: Icons.room_service_outlined,
              label: 'Community Services',
              subtitle: 'Shared contacts and section controls',
              color: AppColors.primaryPurple,
              onTap: () => _open(const AdminCommunityServicesScreen()),
            ),
            _DashboardTileData(
              icon: Icons.campaign_outlined,
              label: 'Official Updates',
              subtitle: 'Draft, publish or unpublish resident notices',
              color: AppColors.primaryPurple,
              onTap: () => _open(const AdminOfficialUpdatesScreen()),
            ),
            _DashboardTileData(
              icon: Icons.contact_phone_outlined,
              label: 'Contacts',
              subtitle: 'Resident directories',
              color: AppColors.brandMagenta,
              onTap: () => _open(const AdminContactsScreen()),
            ),
            _DashboardTileData(
              icon: Icons.campaign_outlined,
              label: 'Promotions',
              subtitle: 'Bookings and payments',
              color: AppColors.primaryPurple,
              onTap: () => _open(const AdminPromotionsScreen()),
            ),
            _DashboardTileData(
              icon: Icons.local_hospital_outlined,
              label: 'Hospitals',
              subtitle: 'Emergency listings',
              color: AppColors.emergencyRed,
              onTap: () => _open(const AdminHospitalsScreen()),
            ),
            _DashboardTileData(
              icon: Icons.notifications_active_outlined,
              label: 'Notifications',
              subtitle: 'Send updates',
              color: const Color(0xFF0F766E),
              onTap: () => _open(const AdminNotificationsScreen()),
            ),
          ],
        ),
      ];

  List<_DashboardSection> get _sections {
    if (_role == 'Admin') return _allSections;
    final allowed = switch (_role) {
      'Manager' => {'Water Supply', 'Namaz Timing', 'Water Timing', 'Shuttle', 'Filtration readings'},
      'WaterOperator' => {'Water Supply'},
      'NamazOperator' => {'Namaz Timing'},
      'FiltrationOperator' => {'Filtration readings'},
      _ => <String>{},
    };
    return _allSections.map((s) => _DashboardSection(title: s.title, tiles: s.tiles.where((t) => allowed.contains(t.label)).toList())).where((s) => s.tiles.isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 720;
    final contentMaxWidth = isWide ? 980.0 : double.infinity;
    final horizontalPad = LayoutBreakpoints.pagePadding(width);

    return Scaffold(
      backgroundColor: AppColors.surfaceLight,
      appBar: buildHeaderTopAppBar(context, showBackButton: widget.showBackButton),
      body: _checkingSession
          ? const Center(child: CircularProgressIndicator(color: AppColors.primaryPurple))
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: contentMaxWidth),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(horizontalPad, 16, horizontalPad, 40),
                  children: [
                    _DashboardHeader(compact: isWide),
                    const SizedBox(height: 22),
                    for (final section in _sections) ...[
                      _SectionLabel(section.title),
                      const SizedBox(height: 10),
                      _DashboardTileGrid(tiles: section.tiles, width: width),
                      const SizedBox(height: 22),
                    ],
                    _SectionLabel('Account'),
                    const SizedBox(height: 10),
                    _DashboardTile(
                      data: _DashboardTileData(
                        icon: Icons.logout_rounded,
                        label: 'Logout',
                        subtitle: 'End admin session',
                        color: AppColors.textMuted,
                        onTap: _logout,
                        muted: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _DashboardHeader extends StatelessWidget {
  final bool compact;

  const _DashboardHeader({required this.compact});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 18 : 16,
        vertical: compact ? 16 : 14,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8EEF2)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF7C3AED), Color(0xFF9333EA)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.admin_panel_settings_outlined, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Admin Dashboard',
                  style: TextStyle(
                    fontSize: MediaQuery.sizeOf(context).width < 400 ? 18 : 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: AppColors.textDark,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Pick a section to update. Changes sync to the app right away.',
                  style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String title;

  const _SectionLabel(this.title);

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toUpperCase(),
      style: const TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.9,
        color: AppColors.textSubtle,
      ),
    );
  }
}

class _DashboardTileGrid extends StatelessWidget {
  final List<_DashboardTileData> tiles;
  final double width;

  const _DashboardTileGrid({required this.tiles, required this.width});

  int get _columns {
    if (width >= 980) return 4;
    if (width >= 720) return 3;
    if (width >= 480) return 2;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final columns = _columns;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: tiles.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        // Fixed short height so wide web layouts stay compact.
        mainAxisExtent: 84,
      ),
      itemBuilder: (context, index) => _DashboardTile(data: tiles[index]),
    );
  }
}

class _DashboardSection {
  final String title;
  final List<_DashboardTileData> tiles;

  const _DashboardSection({required this.title, required this.tiles});
}

class _DashboardTileData {
  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;
  final bool muted;

  const _DashboardTileData({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.onTap,
    this.muted = false,
  });
}

class _DashboardTile extends StatefulWidget {
  final _DashboardTileData data;

  const _DashboardTile({required this.data});

  @override
  State<_DashboardTile> createState() => _DashboardTileState();
}

class _DashboardTileState extends State<_DashboardTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final borderColor = _hovered
        ? data.color.withAlpha(90)
        : (data.muted ? const Color(0xFFE2E8F0) : const Color(0xFFE8EEF2));

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: _hovered ? data.color.withAlpha(10) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: _hovered ? data.color.withAlpha(28) : const Color(0x080F172A),
              blurRadius: _hovered ? 16 : 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: data.onTap,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: data.color.withAlpha(_hovered ? 36 : 24),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(data.icon, color: data.color, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          data.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: data.muted ? AppColors.textMuted : AppColors.textDark,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          data.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSubtle,
                            fontSize: 12,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: _hovered ? data.color : AppColors.textSubtle.withAlpha(160),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
