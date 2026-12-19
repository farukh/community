import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../promotions/sponsor_creative.dart';
import '../admin_common.dart';

class AdminHomeCreativeDialog extends StatefulWidget {
  const AdminHomeCreativeDialog({
    super.key,
    required this.name,
    required this.initial,
    required this.save,
  });

  final String name;
  final Map<String, dynamic> initial;
  final Future<void> Function(Map<String, dynamic>) save;

  @override
  State<AdminHomeCreativeDialog> createState() =>
      _AdminHomeCreativeDialogState();
}

class _AdminHomeCreativeDialogState extends State<AdminHomeCreativeDialog> {
  late bool _card = widget.initial['showVisitingCard'] == true;
  late Uint8List? _image = decodeSponsorImage(widget.initial['homeImage']);
  bool _busy = false;
  String? _error;

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Images',
            extensions: ['png', 'jpg', 'jpeg'],
            mimeTypes: ['image/png', 'image/jpeg'],
            uniformTypeIdentifiers: ['public.png', 'public.jpeg'],
          ),
        ],
      );
      if (file == null) return;
      if (await file.length() > 4 * 1024 * 1024) {
        throw const FormatException('Choose a PNG or JPEG under 4 MB.');
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > 4 * 1024 * 1024) {
        throw const FormatException('Choose a PNG or JPEG under 4 MB.');
      }
      final isPng =
          bytes.length >= 8 &&
          bytes[0] == 137 &&
          bytes[1] == 80 &&
          bytes[2] == 78 &&
          bytes[3] == 71;
      final isJpeg =
          bytes.length >= 3 &&
          bytes[0] == 255 &&
          bytes[1] == 216 &&
          bytes[2] == 255;
      if (!isPng && !isJpeg) {
        throw const FormatException('Choose a PNG or JPEG.');
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          if (descriptor.width > 5000 || descriptor.height > 5000) {
            throw const FormatException(
              'Choose an image under 5000 pixels per side.',
            );
          }
          for (final size in _card ? [900, 720, 600, 480] : [256, 192]) {
            final limit = descriptor.width > descriptor.height
                ? descriptor.width
                : descriptor.height;
            final ratio = limit > size ? size / limit : 1.0;
            final codec = await descriptor.instantiateCodec(
              targetWidth: (descriptor.width * ratio)
                  .round()
                  .clamp(1, size)
                  .toInt(),
              targetHeight: (descriptor.height * ratio)
                  .round()
                  .clamp(1, size)
                  .toInt(),
            );
            try {
              final frame = await codec.getNextFrame();
              try {
                final png = await frame.image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                if (png != null && png.lengthInBytes <= maxSponsorPngBytes) {
                  if (mounted) {
                    setState(
                      () => _image = png.buffer.asUint8List(
                        png.offsetInBytes,
                        png.lengthInBytes,
                      ),
                    );
                  }
                  return;
                }
              } finally {
                frame.image.dispose();
              }
            } finally {
              codec.dispose();
            }
          }
          throw const FormatException(
            'This image is too detailed. Try a smaller file.',
          );
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is FormatException
              ? error.message
              : 'Could not read this image. Try a PNG or JPEG.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await widget.save({
        'showVisitingCard': _card,
        'homeImage': _image == null ? null : base64Encode(_image!),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) handleAdminError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Home sponsor design'),
    scrollable: true,
    content: SizedBox(
      width: 340,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButton<bool>(
            value: _card,
            isExpanded: true,
            items: const [
              DropdownMenuItem(value: false, child: Text('Logo + contact')),
              DropdownMenuItem(value: true, child: Text('Visiting card')),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() {
                    if (_card != value) _image = null;
                    _card = value ?? false;
                    _error = null;
                  }),
          ),
          Text(
            _card
                ? 'Choose a card image. Residents tap it to see the full card.'
                : 'Add an optional logo. Contact details come from the listing.',
          ),
          Wrap(
            children: [
              TextButton.icon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(_image == null ? 'Choose image' : 'Replace image'),
              ),
              if (_image != null && !_card)
                TextButton(
                  onPressed: _busy ? null : () => setState(() => _image = null),
                  child: const Text('Remove logo'),
                ),
            ],
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 8),
          const Text('Home preview'),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF9EB),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Sponsored', style: TextStyle(fontSize: 12)),
                SponsorCreative(
                  name: widget.name,
                  image: _image,
                  visitingCard: _card,
                  preview: true,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy || (_card && _image == null) ? null : _save,
        child: const Text('Save design'),
      ),
    ],
  );
}
