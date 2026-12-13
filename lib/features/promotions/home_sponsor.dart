import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/repositories/promotions_repository.dart';

class HomeSponsor extends StatefulWidget {
  const HomeSponsor({super.key, this.repository});
  final PromotionsRepository? repository;

  @override
  State<HomeSponsor> createState() => _HomeSponsorState();
}

class _HomeSponsorState extends State<HomeSponsor> with WidgetsBindingObserver {
  late final _repository = widget.repository ?? PromotionsRepository();
  late Future<PromotionPlacement> _placement;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _placement = _repository.active();
    _refresh = Timer.periodic(const Duration(minutes: 5), (_) => _reload());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  void _reload() => setState(() => _placement = _repository.active());

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    if (widget.repository == null) _repository.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PromotionPlacement>(
    future: _placement,
    builder: (context, snapshot) {
      final business = snapshot.data?.home;
      final name = business?['name'];
      if (name is! String || name.isEmpty) return const SizedBox.shrink();
      final description = business?['description'] as String?;
      final phone =
          (business?['phoneNumber'] ?? business?['secondaryNumber']) as String?;
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 12, bottom: 16),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF9EB),
          border: Border.all(color: const Color(0xFFE8CF91)),
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Sponsored', style: TextStyle(fontSize: 12)),
            Text(name, style: Theme.of(context).textTheme.titleMedium),
            if (description != null && description.isNotEmpty)
              Text(description),
            if (phone != null && phone.trim().isNotEmpty)
              TextButton.icon(
                icon: const Icon(Icons.call_outlined),
                label: Text('Call $phone'),
                onPressed: () async {
                  final launched = await launchUrl(
                    Uri(scheme: 'tel', path: phone),
                  );
                  if (!launched && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Could not open the dialer.'),
                      ),
                    );
                  }
                },
              ),
          ],
        ),
      );
    },
  );
}
