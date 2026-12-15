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

class _ContactsScreenState extends State<ContactsScreen> {
  late final ContactsRepository _contactsRepository =
      widget.contactsRepository ?? ContactsRepository();
  late final HospitalsRepository _hospitalsRepository =
      widget.hospitalsRepository ?? HospitalsRepository();

  List<ContactCategoryInfo> _categories = const [];
  bool _categoryLoadFailed = false;
  Set<int> _featuredContactIds = const {};
  int _loadGeneration = 0;
  late final PromotionsRepository _promotions =
      widget.promotionsRepository ?? PromotionsRepository();

  @override
  void dispose() {
    if (widget.promotionsRepository == null) _promotions.dispose();
    super.dispose();
  }

  Future<void> _loadPromotion(int generation) async {
    final placement = await _promotions.active();
    if (!mounted || generation != _loadGeneration) return;
    setState(() => _featuredContactIds = placement.featured);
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
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    _loadPromotion(generation);
    setState(() {
      _featuredContactIds = const {};
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _contactsRepository.fetchContacts(),
        _hospitalsRepository.fetchHospitals(),
        _fetchCategories(),
      ]);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _contacts = results[0] as List<CommunityContact>;
        _hospitals = results[1] as List<Hospital>;
        final categories = results[2] as List<ContactCategoryInfo>?;
        _categoryLoadFailed = categories == null;
        if (categories != null) _categories = categories;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  Future<List<ContactCategoryInfo>?> _fetchCategories() async {
    try {
      return await _contactsRepository.fetchCategories();
    } on ApiException catch (e) {
      if (e.isNotFound) {
        return const []; // Older backend still serves built-ins.
      }
      return null; // Keep essential contacts visible if the catalog fails.
    }
  }

  List<CommunityContact> _inCategory(String category) =>
      _contacts.where((c) => c.category == category).toList();

  Future<void> _openInMaps(Hospital hospital) async {
    try {
      if (await launchUrl(
        hospital.mapsUri,
        mode: LaunchMode.externalApplication,
      ))
        return;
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
    if (_loading && _contacts.isEmpty && _hospitals.isEmpty) {
      return const [LoadingStateView(message: 'Loading contacts…')];
    }
    if (_error != null && _contacts.isEmpty && _hospitals.isEmpty) {
      return [ErrorStateView(message: _error!, onRetry: _load)];
    }
    if (_contacts.isEmpty && _hospitals.isEmpty) {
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
      if (_categoryLoadFailed)
        TextButton(
          onPressed: _load,
          child: const Text('Could not refresh categories. Try again'),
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
