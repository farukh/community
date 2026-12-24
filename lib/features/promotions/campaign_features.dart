/// Campaign previews and deals are intentionally available only on snhub.
const campaignFeaturesEnabled =
    String.fromEnvironment('NEIGHBORHUB_ENV') == 'staging';

bool validSponsorPreviewCode(String code) =>
    RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(code);

String? previewCodeFromFragment(String fragment) {
  if (!campaignFeaturesEnabled || !fragment.startsWith('preview=')) return null;
  return fragment.substring('preview='.length);
}

String sponsorPreviewLink(String code) => Uri(
  scheme: 'https', host: 'snhub.runasp.net', path: '/web/',
  fragment: 'preview=$code',
).toString();
