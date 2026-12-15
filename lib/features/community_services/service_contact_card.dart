import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../data/models/community_service_model.dart';
import '../promotions/whatsapp_button.dart';
import 'contact_actions.dart';
import 'community_services_scope.dart';

class ServiceContactCard extends StatelessWidget {
  const ServiceContactCard({
    super.key,
    required this.title,
    required this.contacts,
    this.description,
    this.callLabel,
  });
  final String title;
  final String? description;
  final String? callLabel;
  final List<CommunityServiceContact> contacts;

  @override
  Widget build(BuildContext context) {
    if (contacts.isEmpty) return const SizedBox.shrink();
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (description != null) ...[
              const SizedBox(height: 4),
              Text(description!),
            ],
            for (final contact in contacts) ...[
              const Divider(),
              Text(contact.name, style: Theme.of(context).textTheme.titleSmall),
              if (contact.label?.trim().isNotEmpty ?? false) Text(contact.label!),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  CallContactButton(number: contact.phone, label: callLabel ?? 'Call'),
                  CallContactButton(
                    number: contact.secondPhone,
                    label: 'Call ${contact.secondLabel ?? 'alternate number'}',
                  ),
                  WhatsAppButton(number: contact.whatsAppPhone),
                  HttpsServiceLink(value: contact.bookingUrl, label: 'Open booking'),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class HttpsServiceLink extends StatelessWidget {
  const HttpsServiceLink({super.key, required this.value, required this.label});
  final String? value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(value ?? '');
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return const SizedBox.shrink();
    }
    return TextButton.icon(
      icon: const Icon(Icons.open_in_new),
      label: Text(label),
      onPressed: () async {
        var opened = false;
        try {
          opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
        } catch (_) {
          // Some devices have no handler for external links.
        }
        if (!opened && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not open the link.')),
          );
        }
      },
    );
  }
}

class CommunitySectionScreen extends StatelessWidget {
  const CommunitySectionScreen({super.key, required this.sectionKey});
  final String sectionKey;

  @override
  Widget build(BuildContext context) {
    final section = CommunityServicesScope.section(context, sectionKey);
    return Scaffold(
      appBar: AppBar(title: Text(section == null || section.status == 'hidden' ? 'Community services' : section.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (section == null || section.status == 'hidden')
                const Text('This service is not currently listed.')
              else ...[
                if (section.status == 'temporarily_closed')
                  const Text('Temporarily closed', style: TextStyle(fontWeight: FontWeight.bold)),
                if (section.notice?.trim().isNotEmpty ?? false) Text(section.notice!),
                if (section.status == 'open' &&
                    (section.hours?.trim().isNotEmpty ?? false)) ...[
                  const SizedBox(height: 12),
                  Text(section.hours!),
                ],
                const SizedBox(height: 12),
                if (section.directionsUrl != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: HttpsServiceLink(value: section.directionsUrl, label: 'Directions'),
                  ),
                ServiceContactCard(title: 'Contacts', contacts: section.contacts),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
