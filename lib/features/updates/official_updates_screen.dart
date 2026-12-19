import 'package:flutter/material.dart';

import '../../data/repositories/official_updates_repository.dart';
import '../community_services/community_services_scope.dart';

class OfficialUpdatesScreen extends StatefulWidget {
  const OfficialUpdatesScreen({super.key, this.showBackButton = true});
  final bool showBackButton;

  @override
  State<OfficialUpdatesScreen> createState() => _OfficialUpdatesScreenState();
}

class _OfficialUpdatesScreenState extends State<OfficialUpdatesScreen> {
  final _repo = OfficialUpdatesRepository();
  late Future<List<OfficialNotice>> _notices = _repo.fetch();
  String? _category;

  Future<void> _refresh() async {
    final loading = _repo.fetch();
    setState(() => _notices = loading);
    try {
      await loading;
    } catch (_) {
      // The FutureBuilder presents a retry state.
    }
  }

  @override
  void dispose() {
    _repo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = CommunityServicesScope.officialUpdatesVisible(context);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: widget.showBackButton,
        title: const Text('Official Updates'),
        actions: [
          if (visible)
            IconButton(
              onPressed: _refresh,
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: visible
          ? FutureBuilder<List<OfficialNotice>>(
              future: _notices,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: _refresh,
                      child: const Text('Could not load updates. Try again'),
                    ),
                  );
                }
                final items = snapshot.data ?? const <OfficialNotice>[];
                if (items.isEmpty) {
                  return const Center(child: Text('No current notices.'));
                }
                final categories = items.map((item) => item.category).toSet();
                final selected = categories.contains(_category) ? _category : null;
                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('All'),
                            selected: selected == null,
                            onSelected: (_) => setState(() => _category = null),
                          ),
                          for (final category in categories)
                            ChoiceChip(
                              label: Text(category),
                              selected: selected == category,
                              onSelected: (_) => setState(() => _category = category),
                            ),
                        ],
                      ),
                      for (final item in items)
                        if (selected == null || selected == item.category)
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.category),
                                  Text(item.title, style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 8),
                                  Text(item.body),
                                  const SizedBox(height: 12),
                                  Text('Source: ${item.source} · ${item.publishedDate}'),
                                ],
                              ),
                            ),
                          ),
                    ],
                  ),
                );
              },
            )
          : const Center(child: Text('Official Updates is unavailable.')),
    );
  }
}
