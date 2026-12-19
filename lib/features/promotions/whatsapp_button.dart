import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class WhatsAppButton extends StatelessWidget {
  const WhatsAppButton({
    super.key,
    required this.number,
    this.label = 'WhatsApp',
    this.onTap,
  });
  final String? number;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final value = number;
    if (value == null || !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(value)) {
      return const SizedBox.shrink();
    }
    return TextButton.icon(
      icon: const Icon(Icons.chat_outlined),
      label: Text(label),
      onPressed: () async {
        onTap?.call();
        var opened = false;
        try {
          opened = await launchUrl(
            Uri.https('wa.me', value.substring(1)),
            mode: LaunchMode.externalApplication,
          );
        } catch (_) {
          // Present a normal fallback if no handler is installed.
        }
        if (!opened && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not open WhatsApp.')),
          );
        }
      },
    );
  }
}
