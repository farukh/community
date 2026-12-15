class CommunityServiceContact {
  final String id, name;
  final String? label,
      phone,
      secondLabel,
      secondPhone,
      whatsAppPhone,
      bookingUrl,
      lastVerifiedOn;

  const CommunityServiceContact({
    required this.id,
    required this.name,
    this.label,
    this.phone,
    this.secondLabel,
    this.secondPhone,
    this.whatsAppPhone,
    this.bookingUrl,
    this.lastVerifiedOn,
  });

  factory CommunityServiceContact.fromJson(Map<String, dynamic> json) =>
      CommunityServiceContact(
        id: json['id'] as String,
        name: json['name'] as String,
        label: json['label'] as String?,
        phone: json['phone'] as String?,
        secondLabel: json['secondLabel'] as String?,
        secondPhone: json['secondPhone'] as String?,
        whatsAppPhone: json['whatsAppPhone'] as String?,
        bookingUrl: json['bookingUrl'] as String?,
        lastVerifiedOn: json['lastVerifiedOn'] as String?,
      );
}

class CommunityServiceSection {
  final String key, title, status;
  final String? notice, hours, directionsUrl, featuredCategoryCode;
  final int sortOrder;
  final List<CommunityServiceContact> contacts;

  const CommunityServiceSection({
    required this.key,
    required this.title,
    required this.status,
    this.notice,
    this.hours,
    this.directionsUrl,
    this.featuredCategoryCode,
    this.sortOrder = 0,
    this.contacts = const [],
  });

  bool get isHidden => status == 'hidden';
  bool get isTemporarilyClosed => status == 'temporarily_closed';

  factory CommunityServiceSection.fromJson(Map<String, dynamic> json) =>
      CommunityServiceSection(
        key: json['key'] as String,
        title: json['title'] as String,
        status: json['status'] as String,
        notice: json['notice'] as String?,
        hours: json['hours'] as String?,
        directionsUrl: json['directionsUrl'] as String?,
        featuredCategoryCode: json['featuredCategoryCode'] as String?,
        sortOrder: json['sortOrder'] as int,
        contacts: (json['contacts'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map(CommunityServiceContact.fromJson)
            .toList(growable: false),
      );
}
