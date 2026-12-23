import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../data/models/prayer_time_model.dart';
import '../../data/repositories/prayer_times_repository.dart';
import '../../data/repositories/public_directory_cache.dart';
import 'prayer_details_screen.dart';
import 'prayer_preferences.dart';
import 'prayer_settings_screen.dart';
import 'widgets/prayer_times_widgets.dart';

class PrayerTimesScreen extends StatefulWidget {
  final bool showBackButton;
  final PrayerTimesRepository? repository;

  const PrayerTimesScreen({super.key, this.showBackButton = true, this.repository});

  @override
  State<PrayerTimesScreen> createState() => _PrayerTimesScreenState();
}

class _PrayerTimesScreenState extends State<PrayerTimesScreen> with WidgetsBindingObserver {
  late final PrayerTimesRepository _repository =
      widget.repository ?? PrayerTimesRepository();
  final PrayerPreferences _preferences = PrayerPreferences.instance;

  PrayerDaySnapshot? _snapshot;
  SavedDirectoryList<PrayerTimeSetting>? _settings;
  Timer? _clock;
  bool _refreshing = false;
  bool _saved = false;
  bool _loading = true;
  bool _error = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted || _settings == null) return;
      final now = PrayerDaySnapshot.pakistanNow();
      final changedDay = _snapshot?.now.day != now.day ||
          _snapshot?.now.month != now.month || _snapshot?.now.year != now.year;
      setState(() => _snapshot =
          PrayerTimesRepository.buildSnapshot(_settings!.entries, now));
      if (changedDay) _load();
    });
    _preferences.addListener(_onPreferencesChanged);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _preferences.removeListener(_onPreferencesChanged);
    super.dispose();
  }

  void _onPreferencesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  void _showSettings(SavedDirectoryList<PrayerTimeSetting> settings,
      {required bool saved}) {
    setState(() {
      _settings = settings;
      _snapshot = PrayerTimesRepository.buildSnapshot(
          settings.entries, PrayerDaySnapshot.pakistanNow());
      _saved = saved;
      _loading = false;
      _error = false;
      _errorMessage = null;
    });
  }

  Future<void> _load() async {
    if (_refreshing) return;
    _refreshing = true;
    setState(() {
      _loading = _snapshot == null;
      _error = false;
      _errorMessage = null;
    });
    try {
      final saved = _settings ?? await _repository.readSavedSettings();
      if (!mounted) return;
      if (saved != null) _showSettings(saved, saved: true);

      final updated = await _repository.refreshSettings();
      if (!mounted) return;
      if (updated != null) {
        _showSettings(updated, saved: false);
      } else {
        setState(() {
          _settings = null;
          _snapshot = null;
          _loading = false;
          _error = true;
          _errorMessage = 'No mosque timetable has been published.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _saved = _snapshot != null;
        _error = _snapshot == null;
        _errorMessage = 'Unable to reach the latest mosque timetable. Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _openDetails(PrayerTime prayer) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PrayerDetailsScreen(
          prayer: prayer,
          snapshot: _snapshot!,
          use24Hour: _preferences.use24Hour,
          savedAt: _saved ? _settings?.savedAt : null,
        ),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const PrayerSettingsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final now = _snapshot?.now ?? PrayerDaySnapshot.pakistanNow();

    return Scaffold(
      backgroundColor: AppColors.prayerBackground,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth < 360
                ? 16.0
                : AppSpacing.xl;
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 24),
                  sliver: SliverToBoxAdapter(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth >= 900 ? 720 : 560,
                        ),
                        child: _buildBody(now),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBody(DateTime now) {
    if (_loading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PrayerBrandHeader(
            showBackButton: widget.showBackButton,
            onOpenSettings: _openSettings,
          ),
          const SizedBox(height: AppSpacing.lg),
          const PrayerTimesSkeleton(),
        ],
      );
    }

    if (_error || _snapshot == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PrayerBrandHeader(
            showBackButton: widget.showBackButton,
            onOpenSettings: _openSettings,
          ),
          const SizedBox(height: 48),
          _ErrorCard(
            message: _errorMessage,
            onRetry: _load,
          ),
        ],
      );
    }

    final snapshot = _snapshot!;
    return Stack(
      children: [
        const Positioned(top: 36, right: 0, child: MosqueSilhouette()),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PrayerBrandHeader(
              showBackButton: widget.showBackButton,
              onOpenSettings: _openSettings,
            ),
            const SizedBox(height: AppSpacing.lg),
            PrayerGreeting(now: now),
            const PrayerTimetableLabel(),
            if (_saved && _settings != null)
              Card(
                color: AppColors.prayerLavender,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Saved timetable • May have changed',
                        style: TextStyle(fontWeight: FontWeight.bold,
                          color: AppColors.prayerNavy)),
                      Text('Last synced: ${formatPrayerSync(_settings!.savedAt)} PKT'),
                      const Text('Showing the last published recurring mosque times.'),
                      TextButton(onPressed: _refreshing ? null : _load,
                          child: const Text('Refresh')),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.lg),
            CurrentPrayerCard(
              snapshot: snapshot,
              use24Hour: _preferences.use24Hour,
              onViewAll: () => _openDetails(snapshot.currentPrayer),
            ),
            const SizedBox(height: AppSpacing.lg),
            PrayerScheduleCard(
              snapshot: snapshot,
              use24Hour: _preferences.use24Hour,
              onSelect: _openDetails,
            ),
            const SizedBox(height: AppSpacing.lg),
            NextPrayerCard(
              snapshot: snapshot,
              use24Hour: _preferences.use24Hour,
              onTap: () => _openDetails(snapshot.nextPrayer),
            ),
          ],
        ),
      ],
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final VoidCallback onRetry;
  final String? message;

  const _ErrorCard({required this.onRetry, this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadii.largeAll,
        boxShadow: AppShadows.soft,
      ),
      child: Column(
        children: [
          const Text(
            'Prayer times couldn\'t be updated',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.prayerNavy,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            message ?? 'Check your connection and try again.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.prayerMuted, fontSize: 13),
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primaryPurple,
            ),
            child: const Text('Try Again'),
          ),
        ],
      ),
    );
  }
}
