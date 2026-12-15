import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

Uri? phoneCallUri(String? raw) {
  final value = raw?.trim();
  if (value == null || !RegExp(r'^\+?[0-9 ()-]{3,30}$').hasMatch(value)) {
    return null;
  }
  final dial = value.replaceAll(RegExp(r'[ ()-]'), '');
  if (!RegExp(r'^\+?[0-9]{3,15}$').hasMatch(dial)) return null;
  return Uri(scheme: 'tel', path: dial);
}

class CallContactButton extends StatelessWidget {
  const CallContactButton({
    super.key,
    required this.number,
    this.label = 'Call',
    this.prominent = false,
    this.style,
  });

  final String? number;
  final String label;
  final bool prominent;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    final uri = phoneCallUri(number);
    if (uri == null) return const SizedBox.shrink();
    Future<void> open() async {
      try {
        if (await launchUrl(uri)) return;
      } catch (_) {
        // Desktop browsers may not have a registered dialer.
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not open the dialer. Call ${number!.trim()} manually.',
            ),
          ),
        );
      }
    }

    final text = Text('$label: ${number!.trim()}');
    const icon = Icon(Icons.call_outlined);
    return prominent
        ? FilledButton.icon(
            onPressed: open,
            icon: icon,
            label: text,
            style: style,
          )
        : OutlinedButton.icon(
            onPressed: open,
            icon: icon,
            label: text,
            style: style,
          );
  }
}
