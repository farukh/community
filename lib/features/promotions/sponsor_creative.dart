import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'whatsapp_button.dart';

const maxSponsorPngBytes = 512 * 1024;

Uint8List? decodeSponsorImage(Object? value) {
  if (value is! String || value.length > ((maxSponsorPngBytes + 2) ~/ 3) * 4) {
    return null;
  }
  try {
    final bytes = base64Decode(value);
    return bytes.isEmpty || bytes.length > maxSponsorPngBytes ? null : bytes;
  } on FormatException {
    return null;
  }
}

class SponsorCreative extends StatelessWidget {
  const SponsorCreative({
    super.key,
    required this.name,
    this.category,
    this.image,
    this.visitingCard = false,
    this.phone,
    this.whatsApp,
    this.preview = false,
    this.allowPreviewEnlarge = false,
    this.height = 104,
    this.onCardVisibilityChanged,
    this.onCallTap,
    this.onWhatsAppTap,
  });

  final String name;
  final String? category;
  final Uint8List? image;
  final bool visitingCard;
  final String? phone;
  final String? whatsApp;
  final bool preview;
  final bool allowPreviewEnlarge;
  final double height;
  final ValueChanged<bool>? onCardVisibilityChanged;
  final VoidCallback? onCallTap;
  final VoidCallback? onWhatsAppTap;

  Widget _image(Uint8List bytes, {bool full = false}) => Image.memory(
    bytes,
    fit: BoxFit.contain,
    gaplessPlayback: false,
    semanticLabel: visitingCard ? 'Visiting card for $name' : '$name logo',
    errorBuilder: (context, error, stack) =>
        full ? Text(name) : const Icon(Icons.storefront_outlined),
  );

  Future<void> _call(BuildContext context) async {
    onCallTap?.call();
    var opened = false;
    try {
      opened = await launchUrl(Uri(scheme: 'tel', path: phone));
    } catch (_) {
      // A browser or device may not have a dialer.
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the dialer.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = image;
    final canCall = phone?.trim().isNotEmpty == true;
    if (visitingCard && bytes != null) {
      return SizedBox(
        height: height,
        width: double.infinity,
        child: Semantics(
          button: !preview || allowPreviewEnlarge,
          label: 'View visiting card for $name',
          child: InkWell(
            onTap: preview && !allowPreviewEnlarge
                ? null
                : () async {
                    onCardVisibilityChanged?.call(true);
                    try {
                      await showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(name),
                          content: SizedBox(
                            width: 680,
                            child: SingleChildScrollView(
                              child: _image(bytes, full: true),
                            ),
                          ),
                          actions: [
                            if (canCall)
                              TextButton.icon(
                                onPressed: preview ? null : () => _call(context),
                                icon: const Icon(Icons.call_outlined),
                                label: const Text('Call'),
                              ),
                            if (!preview) WhatsAppButton(number: whatsApp, onTap: onWhatsAppTap),
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                      );
                    } finally {
                      onCardVisibilityChanged?.call(false);
                    }
                  },
            child: Tooltip(
              message: preview ? 'Visiting card preview' : 'Tap to enlarge',
              child: _image(bytes),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: Row(
        children: [
          if (bytes != null) ...[
            SizedBox.square(dimension: 48, child: _image(bytes)),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (category?.isNotEmpty == true)
                  Text(category!, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          if (canCall)
            TextButton(
              onPressed: preview ? null : () => _call(context),
              child: const Text('Call'),
            )
          else if (!preview)
            WhatsAppButton(number: whatsApp, onTap: onWhatsAppTap)
          else
            const TextButton(onPressed: null, child: Text('Call')),
        ],
      ),
    );
  }
}
