import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/app_assets.dart';
import '../../core/constants/app_colors.dart';
import '../../core/network/api_client.dart';
import '../../data/models/contact_model.dart';
import '../../data/models/hospital_model.dart';
import '../../data/repositories/contacts_repository.dart';
import '../../data/repositories/hospitals_repository.dart';
import '../../data/repositories/promotions_repository.dart';
import '../../data/repositories/public_directory_cache.dart';
import '../../shared/widgets/async_state_views.dart';
import '../../shared/widgets/header_top_app_bar.dart';
import '../community_services/contact_actions.dart';
import '../promotions/whatsapp_button.dart';

class ContactsScreen extends StatefulWidget {
  final bool showBackButton;

  final ContactsRepository? contactsRepository;
  final HospitalsRepository? hospitalsRepository;
  final PromotionsRepository? promotionsRepository;

  const ContactsScreen({
    super.key,
    this.showBackButton = true,
    this.contactsRepository,
    this.hospitalsRepository,
    this.promotionsRepository,
  });

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen>
    with WidgetsBindingObserver {
  late final ContactsRepository _contactsRepository =
      widget.contactsRepository ?? ContactsRepository();
  late final HospitalsRepository _hospitalsRepository =
      widget.hospitalsRepository ?? HospitalsRepository();
  late final PromotionsRepository _promotions =
      widget.promotionsRepository ?? PromotionsRepository();
  final _cache = PublicDirectoryCache();

  List<ContactCategoryInfo> _categories = const [];
  Set<int> _featuredContactIds = const {};
  final _savedAt = <String, DateTime>{};
  final _showingSaved = <String>{};
  bool _unableToRefresh = false;
  bool _readCache = false;
  Future<void>? _refreshing;

  static const _contactsKey = 'contacts';
  static const _hospitalsKey = 'hospitals';
  static const _categoriesKey = 'categories';

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.promotionsRepository == null) _promotions.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  List<CommunityContact> _directoryContacts(String category) {
    final contacts = _inCategory(category);
    if (_featuredContactIds.isEmpty) return contacts;
    return [
      ...contacts.where((contact) => _featuredContactIds.contains(contact.id)),
      ...contacts.where((contact) => !_featuredContactIds.contains(contact.id)),
    ];
  }

  List<CommunityContact> _contacts = const [];
  List<Hospital> _hospitals = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() => _refreshing ??= _refresh().whenComplete(() {
    _refreshing = null;
  });

  Future<void> _refresh() async {
    setState(() {
      // Paid placements are always live. Never restore their ranking or badges.
      _featuredContactIds = const {};
      _loading = true;
      _unableToRefresh = false;
    });
    if (!_readCache) {
      _readCache = true;
      await Future.wait([
        _restore(_contactsKey, CommunityContact.fromJson, (v) => _contacts = v),
        _restore(_hospitalsKey, Hospital.fromJson, (v) => _hospitals = v),
        _restore(
          _categoriesKey,
          ContactCategoryInfo.fromJson,
          (v) => _categories = v,
        ),
      ]);
    }
    if (!mounted) return;
    // Fetch independently so a failed hospital or categories request never
    // blocks emergency numbers that were received or saved successfully.
    await Future.wait([
      _fetch(
        _contactsKey,
        _contactsRepository.fetchContacts,
        (v) => _contacts = v,
        (v) => {'id': v.id, ...v.toRequestJson()},
      ).then((fresh) async {
        if (!fresh || !mounted) return;
        try {
          final promotion = await _promotions.active();
          if (mounted) setState(() => _featuredContactIds = promotion.featured);
        } catch (_) {
          // Promotions are optional and never prevent directory access.
        }
      }),
      _fetch(
        _hospitalsKey,
        _hospitalsRepository.fetchHospitals,
        (v) => _hospitals = v,
        (v) => {'id': v.id, ...v.toRequestJson()},
      ),
      _fetch(
        _categoriesKey,
        _fetchCategories,
        (v) => _categories = v,
        (v) => {'code': v.code, 'name': v.name},
      ),
    ]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _restore<T>(
    String key,
    T Function(Map<String, dynamic>) decode,
    void Function(List<T>) apply,
  ) async {
    final saved = await _cache.read(key, decode);
    if (!mounted || saved == null) return;
    setState(() {
      apply(saved.entries);
      _savedAt[key] = saved.savedAt;
      _showingSaved.add(key);
    });
  }

  Future<bool> _fetch<T>(
    String key,
    Future<List<T>> Function() fetch,
    void Function(List<T>) apply,
    Map<String, dynamic> Function(T) encode,
  ) async {
    try {
      final entries = await fetch();
      final now = DateTime.now();
      // Skip writes after disposal to avoid overwriting a newer view's data.
      if (!mounted) return false;
      setState(() {
        apply(entries);
        _savedAt[key] = now;
        _showingSaved.remove(key);
      });
      await _cache.save(key, now, entries.map(encode));
      return true;
    } catch (_) {
      if (mounted) {
        setState(() {
          _unableToRefresh = true;
          if (_savedAt.containsKey(key)) _showingSaved.add(key);
        });
      }
      return false;
    }
  }

  Future<List<ContactCategoryInfo>> _fetchCategories() async {
    try {
      return await _contactsRepository.fetchCategories();
    } on ApiException catch (e) {
      if (e.isNotFound && !_savedAt.containsKey(_categoriesKey)) {
        return const []; // Older backend still serves built-ins.
      }
      rethrow; // Retain saved category names while the catalog is unavailable.
    }
  }

  List<CommunityContact> _inCategory(String category) =>
      _contacts.where((c) => c.category == category).toList();

  Future<void> _openInMaps(Hospital hospital) async {
    try {
      if (await launchUrl(
        hospital.mapsUri,
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // An external handler may be unavailable on the current device.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Google Maps.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundWhite,
      appBar: buildHeaderTopAppBar(
        context,
        showBackButton: widget.showBackButton,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Important Numbers',
                style: TextStyle(
                  color: AppColors.textDark,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Call a community service or emergency contact. Use the copy button to save an emergency number.',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 24),
              ..._buildContent(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildContent() {
    final hasContacts = _contacts.isNotEmpty || _hospitals.isNotEmpty;
    if (!hasContacts && _loading) {
      return const [LoadingStateView(message: 'Loading contacts…')];
    }
    if (!hasContacts && _unableToRefresh) {
      return [
        ErrorStateView(
          message: 'Could not load contact numbers. Check your connection and try again.',
          onRetry: _load,
        ),
      ];
    }
    if (!hasContacts) {
      return const [
        EmptyStateView(
          icon: Icons.contact_phone_outlined,
          title: 'No contacts yet',
          message: 'Community contact numbers will appear here once added.',
        ),
      ];
    }

    final emergency = _inCategory(ContactCategory.emergency);
    final security = _inCategory(ContactCategory.security);
    final maintenance = _inCategory(ContactCategory.maintenance);
    final additionalCategories = _categories.where(
      (category) => !ContactCategory.all.contains(category.code),
    );

    return [
      if (_showingSaved.isNotEmpty) _savedNotice(),
      for (final contact in emergency) _EmergencyCard(contact: contact),
      if (emergency.isNotEmpty) const SizedBox(height: 16),
      if (security.isNotEmpty)
        _DirectorySection(
          title: 'Security and Safety',
          badge: '24/7 Available',
          contacts: security,
        ),
      if (maintenance.isNotEmpty)
        _DirectorySection(
          title: 'Maintenance & Repairs',
          contacts: maintenance,
        ),
      _HospitalsSection(hospitals: _hospitals, onOpen: _openInMaps),
      if (_unableToRefresh)
        TextButton(
          onPressed: _load,
          child: const Text('Could not refresh all contact details. Try again'),
        ),
      for (final category in additionalCategories)
        if (_inCategory(category.code).isNotEmpty)
          _DirectorySection(
            title: category.name,
            contacts: _directoryContacts(category.code),
            featuredContactIds: _featuredContactIds,
          ),
    ];
  }

  Widget _savedNotice() {
    final oldest = _showingSaved
        .map((key) => _savedAt[key]!)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final local = MaterialLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        'Showing saved contact details. Last synced: '
        '${local.formatCompactDate(oldest)} at '
        '${local.formatTimeOfDay(TimeOfDay.fromDateTime(oldest))}.',
        style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
      ),
    );
  }
}

IconData _emergencyIconFor(String name) {
  final lower = name.toLowerCase();
  if (lower.contains('medical') ||
      lower.contains('hospital') ||
      lower.contains('ambulance')) {
    return Icons.medical_services_outlined;
  }
  if (lower.contains('police') ||
      lower.contains('security') ||
      lower.contains('qrf')) {
    return Icons.shield_outlined;
  }
  if (lower.contains('fire')) return Icons.local_fire_department_outlined;
  return Icons.emergency_outlined;
}

String _serviceIconFor(CommunityContact contact) {
  final lower = contact.name.toLowerCase();
  if (lower.contains('gate')) return AppAssets.communityGateIcon;
  if (lower.contains('patrol') || lower.contains('security')) {
    return AppAssets.neighborhoodPatrol;
  }
  if (lower.contains('plumb') || lower.contains('water')) {
    return AppAssets.plumbing;
  }
  if (lower.contains('electric') || lower.contains('power')) {
    return AppAssets.electricity;
  }
  if (contact.category == ContactCategory.security) {
    return AppAssets.neighborhoodPatrol;
  }
  return AppAssets.buildingMain;
}

class _EmergencyCard extends StatelessWidget {
  const _EmergencyCard({required this.contact});

  final CommunityContact contact;

  @override
  Widget build(BuildContext context) {
    final hasPrimary = phoneCallUri(contact.phoneNumber) != null;
    final hasSecondary = phoneCallUri(contact.secondaryNumber) != null;
    const ink = Color(0xFF172433);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE1E7ED)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_emergencyIconFor(contact.name), color: ink),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    contact.name,
                    style: const TextStyle(
                      color: ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (hasPrimary)
              _EmergencyNumberRow(number: contact.phoneNumber!, label: 'Call'),
            if (hasPrimary && hasSecondary) const SizedBox(height: 4),
            if (hasSecondary)
              _EmergencyNumberRow(
                number: contact.secondaryNumber!,
                label: contact.secondaryNumberLabel == null
                    ? 'Call alternate'
                    : 'Call ${contact.secondaryNumberLabel}',
              ),
            if (!hasPrimary && !hasSecondary)
              Text(
                contact.description ?? 'Number coming soon',
                style: const TextStyle(color: ink),
              ),
            WhatsAppButton(number: contact.whatsAppNumber),
          ],
        ),
      ),
    );
  }
}

class _EmergencyNumberRow extends StatelessWidget {
  const _EmergencyNumberRow({required this.number, required this.label});

  final String number;
  final String label;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF16324C);
    return Row(
      children: [
        Expanded(
          child: CallContactButton(
            number: number,
            label: label,
            style: OutlinedButton.styleFrom(
              foregroundColor: ink,
              backgroundColor: const Color(0xFFF1F6FC),
              side: const BorderSide(color: Color(0xFF60758A)),
              minimumSize: const Size(0, 48),
              visualDensity: VisualDensity.standard,
              alignment: Alignment.centerLeft,
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Copy ${number.trim()}',
          color: ink,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          visualDensity: VisualDensity.standard,
          icon: const Icon(Icons.copy_outlined),
          onPressed: () async {
            var copied = false;
            try {
              await Clipboard.setData(ClipboardData(text: number.trim()));
              copied = true;
            } catch (_) {
              // A restricted browser may not permit clipboard access.
            }
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    copied
                        ? 'Number copied.'
                        : 'Could not copy ${number.trim()}.',
                  ),
                ),
              );
            }
          },
        ),
      ],
    );
  }
}

class _DirectorySection extends StatelessWidget {
  final String title;
  final String? badge;
  final List<CommunityContact> contacts;
  final Set<int> featuredContactIds;

  const _DirectorySection({
    required this.title,
    this.badge,
    this.featuredContactIds = const {},
    required this.contacts,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: const Color(0x1FDFEAFA),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 24,
                decoration: BoxDecoration(
                  color: AppColors.primaryPurple,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.textDark,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x8FFACC15),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge!,
                    style: const TextStyle(
                      color: AppColors.noticeGoldText,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          for (final contact in contacts)
            _ServiceRow(
              contact: contact,
              sponsored: featuredContactIds.contains(contact.id),
            ),
        ],
      ),
    );
  }
}

class _ServiceRow extends StatelessWidget {
  final CommunityContact contact;

  const _ServiceRow({required this.contact, this.sponsored = false});
  final bool sponsored;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: sponsored ? const Color(0xFFFFF9EB) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderCard),
      ),
      child: Row(
        children: [
          Image.asset(
            _serviceIconFor(contact),
            width: 40,
            height: 40,
            fit: BoxFit.contain,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sponsored)
                  const Text('Sponsored', style: TextStyle(fontSize: 11)),
                Text(
                  contact.name,
                  style: const TextStyle(
                    color: AppColors.textDark,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                _DirectoryContactActions(contact: contact),
                if (contact.description != null)
                  Text(
                    contact.description!,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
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

class _HospitalsSection extends StatelessWidget {
  final List<Hospital> hospitals;
  final ValueChanged<Hospital> onOpen;

  const _HospitalsSection({required this.hospitals, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Nearby Hospitals',
          style: TextStyle(
            color: AppColors.textDark,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Call a listed number or open directions in Google Maps.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 12),
        if (hospitals.isEmpty)
          const EmptyStateView(
            icon: Icons.local_hospital_outlined,
            title: 'No hospitals listed',
            message: 'Hospital locations will appear here once added.',
          )
        else
          for (final hospital in hospitals)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.local_hospital_outlined),
                      title: Text(hospital.name),
                      subtitle: Text(hospital.address),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (hospital.emergencyVerifiedOn != null)
                          CallContactButton(
                            number: hospital.emergencyNumber,
                            label: 'Call Emergency',
                            prominent: true,
                          ),
                        CallContactButton(
                          number: hospital.receptionNumber,
                          label: 'Call Reception',
                        ),
                        CallContactButton(
                          number: hospital.secondaryNumber,
                          label:
                              'Call ${hospital.secondaryNumberLabel ?? "other line"}',
                        ),
                        TextButton.icon(
                          onPressed: () => onOpen(hospital),
                          icon: const Icon(Icons.directions_outlined),
                          label: const Text('Directions'),
                        ),
                        WhatsAppButton(
                          number: hospital.whatsAppNumber,
                          label: 'WhatsApp (non-urgent)',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _DirectoryContactActions extends StatelessWidget {
  const _DirectoryContactActions({required this.contact});

  final CommunityContact contact;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 6,
    children: [
      CallContactButton(number: contact.phoneNumber),
      CallContactButton(
        number: contact.secondaryNumber,
        label: contact.secondaryNumberLabel == null
            ? 'Call alternate'
            : 'Call ${contact.secondaryNumberLabel}',
      ),
      WhatsAppButton(number: contact.whatsAppNumber),
    ],
  );
}
