import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_colors.dart';
import '../../core/network/api_config.dart';
import '../community_services/contact_actions.dart';
import '../contacts/contacts_screen.dart';
import '../namaztiming/prayer_times_screen.dart';
import '../promotions/whatsapp_button.dart';
import '../shuttle/shuttle_service_screen.dart';
import '../water/water_supply_screen.dart';
import '../water/water_timing_screen.dart';
import 'assistant_service.dart';
import 'assistant_language.dart';

/// Feature gate is build-time and explicit; production and legacy builds
/// cannot expose the experimental assistant until separately approved.
const askNeighborHubEnabled = ApiConfig.buildEnvironment == 'staging';

class AskNeighborHubEntry extends StatelessWidget {
  const AskNeighborHubEntry({super.key});
  @override
  Widget build(BuildContext context) {
    if (!askNeighborHubEnabled) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Card(
        color: const Color(0xFFF2EAFD),
        margin: EdgeInsets.zero,
        elevation: 0,
        child: ListTile(
          leading: const Icon(
            Icons.auto_awesome_outlined,
            color: AppColors.primaryPurple,
          ),
          title: const Text(
            'Ask NeighborHub',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: const Text('Water, shuttle and contacts • Beta'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const AskNeighborHubScreen(),
            ),
          ),
        ),
      ),
    );
  }
}

class AskNeighborHubScreen extends StatefulWidget {
  const AskNeighborHubScreen({super.key, this.service});
  final ResidentAssistantService? service;

  @override
  State<AskNeighborHubScreen> createState() => _AskNeighborHubScreenState();
}

class _AskNeighborHubScreenState extends State<AskNeighborHubScreen> {
  final _text = TextEditingController();
  late final _service = widget.service ?? ResidentAssistantService();
  String? _query;
  AssistantAnswer? _answer;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _ask(String value) async {
    final q = value.trim();
    if (_busy || q.isEmpty || q.length > 240) return;
    FocusScope.of(context).unfocus();
    _text.clear();
    setState(() {
      _busy = true;
      _query = q;
      _answer = null;
    });
    final answer = await _service.answer(q);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _answer = answer;
    });
  }

  Widget _destination(AssistantAnswer answer, AssistantLanguage language) {
    final destination = answer.destination;
    if (destination == null) return const SizedBox.shrink();
    final (label, page) = switch (destination) {
      AssistantDestination.waterSupply => (
        language.pick('Open Water Supply', 'Water Supply kholain', 'واٹر سپلائی کھولیں'),
        WaterSupplyScreen(showBackButton: true, initialBlockId: answer.blockId),
      ),
      AssistantDestination.shuttle => (
        language.pick('Open Shuttle Service', 'Shuttle Service kholain', 'شٹل سروس کھولیں'),
        const ShuttleServiceScreen(showBackButton: true),
      ),
      AssistantDestination.contacts => (
        language.pick('Open Contacts', 'Contacts kholain', 'روابط کھولیں'),
        const ContactsScreen(showBackButton: true),
      ),
      AssistantDestination.waterPlant => (
        language.pick('Open Water Filtration', 'Water Filtration kholain', 'واٹر فلٹریشن کھولیں'),
        const WaterTimingScreen(showBackButton: true),
      ),
      AssistantDestination.prayer => (
        language.pick('Open Namaz Timing', 'Namaz Timing kholain', 'نماز ٹائمنگ کھولیں'),
        const PrayerTimesScreen(showBackButton: true),
      ),
    };
    return TextButton.icon(
      icon: const Icon(Icons.open_in_new),
      label: Text(label),
      onPressed: () =>
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => page)),
    );
  }

  String _savedLabel(DateTime date, AssistantLanguage language) {
    final value = date.toUtc().add(const Duration(hours: 5));
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${two(value.day)}/${two(value.month)}/${value.year} ${two(value.hour)}:${two(value.minute)} PKT';
    return language.pick(
      'Saved data • Last updated $stamp. Verify if urgent.',
      'Mehfooz maloomat • Aakhri update $stamp. Zaroorat ho to tasdeeq karein.',
      'محفوظ معلومات • آخری اپ ڈیٹ $stamp۔ ضرورت ہو تو تصدیق کریں۔',
    );
  }

  @override
  Widget build(BuildContext context) {
    final answer = _answer;
    final language = AssistantLanguage.detect(_query ?? '');
    final direction = language.isRtl ? TextDirection.rtl : TextDirection.ltr;
    return Scaffold(
      backgroundColor: AppColors.surfaceLight,
      appBar: AppBar(title: const Text('Ask NeighborHub')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'How can I help?',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Ask about your community in English, Urdu or Roman Urdu. Beta: answers use NeighborHub’s published data, not a general AI chatbot.',
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final prompt in [
                      'When is my water supply?',
                      'Next shuttle?',
                      'Find a plumber',
                      'Namaz timing',
                    ])
                      ActionChip(
                        label: Text(prompt),
                        onPressed: _busy ? null : () => _ask(prompt),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _text,
                  maxLength: 240,
                  inputFormatters: [LengthLimitingTextInputFormatter(240)],
                  textInputAction: TextInputAction.search,
                  onSubmitted: _ask,
                  decoration: const InputDecoration(
                    labelText: 'Ask a community question',
                    hintText: 'Pani kab ayega?',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 6),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _ask(_text.text),
                  icon: const Icon(Icons.search),
                  label: const Text('Ask'),
                ),
                if (_query != null) ...[
                  const SizedBox(height: 24),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Card(
                      elevation: 0,
                      color: const Color(0xFFEDE1FF),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_query!, textDirection: direction),
                      ),
                    ),
                  ),
                ],
                if (_busy) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 10),
                  Text(language.pick('Checking community information…', 'Maloomat check ho rahi hain…', 'معلومات کی جانچ ہو رہی ہے…'), textDirection: direction),
                ],
                if (answer != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    key: const ValueKey('assistant-answer-card'),
                    elevation: 2,
                    shadowColor: AppColors.purpleShadow,
                    color: AppColors.backgroundWhite,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: AppColors.primaryPurple, width: 1.5),
                    ),
                    child: Directionality(
                      textDirection: direction,
                      child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.lightPurpleBg,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.auto_awesome, size: 19, color: AppColors.primaryPurple),
                                const SizedBox(width: 8),
                                Flexible(child: Text(
                                  language.pick('NEIGHBORHUB ANSWER', 'NEIGHBORHUB KA JAWAB', 'نیبر ہب کا جواب'),
                                  style: const TextStyle(color: AppColors.primaryPurple, fontWeight: FontWeight.w800, fontSize: 13),
                                )),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          SelectableText(
                            answer.message,
                            key: const ValueKey('assistant-answer-text'),
                            textDirection: direction,
                            style: const TextStyle(color: AppColors.textDark, fontWeight: FontWeight.w600, fontSize: 18, height: 1.55),
                          ),
                          if (answer.source != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              language.pick('Source: ${answer.source}', 'Zariya: ${answer.source}', 'ذریعہ: ${answer.source}'),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                          if (answer.savedAt != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              _savedLabel(answer.savedAt!, language),
                              style: const TextStyle(
                                color: Color(0xFF8A4D00),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          for (final c in answer.contacts) ...[
                            const Divider(),
                            Text(
                              c.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (c.description?.isNotEmpty == true)
                              Text(c.description!),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                CallContactButton(number: c.phoneNumber, label: language.pick('Call', 'Call', 'کال')),
                                CallContactButton(
                                  number: c.secondaryNumber,
                                  label: c.secondaryNumberLabel ?? language.pick('Alternate', 'Doosra number', 'متبادل نمبر'),
                                ),
                                WhatsAppButton(number: c.whatsAppNumber, label: language.pick('WhatsApp', 'WhatsApp', 'واٹس ایپ')),
                              ],
                            ),
                          ],
                          _destination(answer, language),
                        ],
                      ),
                    ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'Your question is processed locally; only existing community data is requested. No AI subscription is required.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
