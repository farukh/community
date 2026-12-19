import 'dart:async';
import 'package:flutter/material.dart';
import '../../data/models/community_service_model.dart';
import '../../data/repositories/community_services_repository.dart';

const builtInCommunityServiceKeys = {
  'water_filtration', 'water_supply', 'shuttle', 'gym', 'local_rides', 'official_updates',
};

class CommunityServicesScope extends StatefulWidget {
  const CommunityServicesScope({super.key, required this.child, this.load});
  final Widget child;
  final Future<List<CommunityServiceSection>> Function()? load;

  static List<CommunityServiceSection> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CommunityServicesData>()
          ?.sections ?? const [];

  static CommunityServiceSection? section(BuildContext context, String key) {
    for (final section in of(context)) {
      if (section.key == key) return section;
    }
    return null;
  }

  static bool officialUpdatesVisible(BuildContext context) =>
      section(context, 'official_updates')?.status == 'open';

  static Iterable<CommunityServiceSection> custom(BuildContext context) =>
      of(context).where((s) => !builtInCommunityServiceKeys.contains(s.key) &&
          s.status != 'hidden');

  static Future<void> refresh(BuildContext context) async {
    final scope = context.getInheritedWidgetOfExactType<_CommunityServicesData>();
    await scope?.refresh();
  }

  @override
  State<CommunityServicesScope> createState() => _CommunityServicesScopeState();
}

class _CommunityServicesScopeState extends State<CommunityServicesScope>
    with WidgetsBindingObserver {
  final _repository = CommunityServicesRepository();
  List<CommunityServiceSection> _sections = const [];
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _repository.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final request = ++_generation;
    try {
      final fetched = await (widget.load ?? _repository.fetchSections)();
      if (mounted && request == _generation) {
        setState(() => _sections = List.unmodifiable(fetched));
      }
    } catch (_) {
      // The existing timetables must still work if settings are unavailable.
    }
  }

  @override
  Widget build(BuildContext context) => _CommunityServicesData(
        sections: _sections,
        refresh: _refresh,
        child: widget.child,
      );
}

class _CommunityServicesData extends InheritedWidget {
  const _CommunityServicesData({
    required this.sections,
    required this.refresh,
    required super.child,
  });
  final List<CommunityServiceSection> sections;
  final Future<void> Function() refresh;

  @override
  bool updateShouldNotify(_CommunityServicesData oldWidget) =>
      oldWidget.sections != sections;
}
