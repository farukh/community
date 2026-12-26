import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../promotions/sponsor_creative.dart';
import '../../promotions/home_sponsor.dart';
import '../../promotions/campaign_features.dart';
import '../admin_common.dart';

class AdminHomeCreativeDialog extends StatefulWidget {
  const AdminHomeCreativeDialog({
    super.key,
    required this.name,
    required this.initial,
    required this.save,
    this.isDraft = false,
    this.isDeal = false,
  });

  final String name;
  final bool isDraft;
  final bool isDeal;
  final Map<String, dynamic> initial;
  final Future<void> Function(Map<String, dynamic>) save;

  @override
  State<AdminHomeCreativeDialog> createState() =>
      _AdminHomeCreativeDialogState();
}

class _AdminHomeCreativeDialogState extends State<AdminHomeCreativeDialog> {
  late bool _card = widget.initial['showVisitingCard'] == true;
  late Uint8List? _image = decodeSponsorImage(widget.initial['homeImage']);
  late final _offer = TextEditingController(text: widget.initial['campaignOffer'] as String? ?? '');
  bool _busy = false;
  String? _error;

  @override
  void dispose() { _offer.dispose(); super.dispose(); }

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
      for (final size in _card ? [900, 720, 600, 480] : [256, 192]) {
        // The engine handles sizing on web and native; ImageDescriptor.width
        // is not supported for encoded images on Flutter web.
        final codec = await ui.instantiateImageCodecWithSize(
          await ui.ImmutableBuffer.fromUint8List(bytes),
          getTargetSize: (width, height) {
            if (width > 5000 || height > 5000) {
              throw const FormatException(
                'Choose an image under 5000 pixels per side.',
              );
            }
            final limit = width > height ? width : height;
            final ratio = limit > size ? size / limit : 1.0;
            return ui.TargetImageSize(
              width: (width * ratio).round().clamp(1, size).toInt(),
              height: (height * ratio).round().clamp(1, size).toInt(),
            );
          },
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
        if (campaignFeaturesEnabled) 'campaignOffer': _offer.text.trim(),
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
    title: Text(widget.isDraft ? 'Private campaign draft' : widget.isDeal ? 'Local Deal design' : 'Home sponsor design'),
    scrollable: true,
    content: SizedBox(
      width: 340,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Design format'),
          DropdownButton<bool>(
            value: _card,
            isExpanded: true,
            items: [
              const DropdownMenuItem(value: false, child: Text('Logo + contact')),
              DropdownMenuItem(value: true, child: Text(campaignFeaturesEnabled ? 'Visiting card / campaign banner' : 'Visiting card')),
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
                ? 'Choose a wide visiting card or seasonal offer banner. Residents tap to enlarge.'
                : 'Add an optional logo. Contact details come from the listing.',
          ),
          if (campaignFeaturesEnabled) TextField(
            controller: _offer, enabled: !_busy, maxLength: 80,
            decoration: InputDecoration(labelText: widget.isDeal ? 'Local Deal offer (required)' : 'Offer text (optional)',
              hintText: 'e.g. New Year — 20% off', helperText: widget.isDraft
                ? 'Required for a separate Local Deal booking; optional for Home banner.'
                : widget.isDeal ? 'Displayed only as a separately paid Local Deal.'
                : 'Banner copy only. Book a separate Local Deal to appear in that section.',
              helperMaxLines: 4),
            onChanged: (_) => setState(() {}),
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
          if (!widget.isDeal) ...[
          const Text('Home sponsor design preview'),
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
                if (campaignFeaturesEnabled && _offer.text.trim().isNotEmpty)
                  Text(_offer.text.trim(), style: const TextStyle(fontWeight: FontWeight.w700)),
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
          if (campaignFeaturesEnabled && (widget.isDraft || widget.isDeal) && _offer.text.trim().isNotEmpty)
            LocalDealsRow(preview: true, deals: [{
              'name': widget.name, 'campaignOffer': _offer.text.trim(),
              if (_image != null) 'homeImage': base64Encode(_image!),
            }]),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy || (_card && _image == null) || (widget.isDeal && _offer.text.trim().isEmpty) ? null : _save,
        child: Text(widget.isDraft ? 'Save draft' : 'Save design'),
      ),
    ],
  );
}
