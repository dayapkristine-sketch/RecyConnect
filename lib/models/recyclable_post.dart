import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

enum PostStatus { posted, accepted, collected, sold, cancelled }

extension PostStatusX on PostStatus {
  String get label {
    switch (this) {
      case PostStatus.posted:
        return 'Posted';
      case PostStatus.accepted:
        return 'Accepted';
      case PostStatus.collected:
        return 'Collected';
      case PostStatus.sold:
        return 'Sold';
      case PostStatus.cancelled:
        return 'Cancelled';
    }
  }

  bool get isClosed =>
      this == PostStatus.collected ||
      this == PostStatus.sold ||
      this == PostStatus.cancelled;
}

enum OfferStatus { pending, accepted, declined }

const kOfferUnits = ['total', 'per kg', 'per piece'];
const kMeasurementUnits = [
  'kg',
  'grams',
  'tons',
  'pieces',
  'bottles',
  'sacks',
  'bags',
  'boxes',
  'liters',
  'meters',
  'bundles',
];

class PriceOffer {
  PriceOffer({
    required this.id,
    required this.postId,
    required this.collectorUsername,
    required this.collectorName,
    required this.collectorPhone,
    required this.isJunkShop,
    this.providerUid,
    required this.amount,
    required this.unit,
    this.message = '',
    this.status = OfferStatus.pending,
    DateTime? sentAt,
  }) : sentAt = sentAt ?? DateTime.now();

  final String id;
  final String postId;
  final String collectorUsername;
  final String collectorName;
  final String collectorPhone;
  final bool isJunkShop;
  final String? providerUid;
  final double amount;
  final String unit;
  final String message;
  OfferStatus status;
  final DateTime sentAt;

  String get label => '₱${fmtMoney(amount)} $unit';

  double? estimatedTotalFor(RecyclablePost post) {
    if (unit == 'total') return amount;
    if (unit == 'per ${post.unit}') return amount * post.quantity;
    return null;
  }
}

class RecyclablePost {
  RecyclablePost({
    required this.id,
    this.householdUid,
    this.acceptedProviderUid,
    required this.householdUsername,
    required this.householdName,
    required this.householdPhone,
    required this.material,
    required this.quantity,
    required this.unit,
    required this.location,
    required this.address,
    required this.scheduleLabel,
    this.scheduledAt,
    this.notes = '',
    this.photo,
    this.photoUrl,
    this.priceRequested = false,
    this.highValue = false,
    this.anonymous = false,
    this.requiresPrivacyMigration = false,
    this.privateDetailsLoaded = true,
    this.barangay = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;

  /// Firebase UID of the household that owns this post.
  /// It must never be replaced by a provider UID during offer/status updates.
  String? householdUid;
  String? acceptedProviderUid;
  final String householdUsername;
  String householdName;
  String householdPhone;
  final String material;
  final double quantity;
  final String unit; // 'kg' or 'pcs'
  LatLng location; // Exact after authorization; approximate while open.
  String address;

  /// Barangay shown to collectors before an offer is accepted.
  String barangay;
  final String scheduleLabel;
  final DateTime? scheduledAt;
  final String notes;
  final Uint8List? photo;
  final String? photoUrl;
  final bool priceRequested;
  final bool highValue;
  final bool anonymous;
  final DateTime createdAt;

  PostStatus status = PostStatus.posted;
  final List<PriceOffer> offers = [];
  String? acceptedOfferId;
  String? collectorUsername;
  String? cancelReason;
  String? cancelledBy;
  DateTime? completedAt;
  bool requiresPrivacyMigration;
  bool privateDetailsLoaded;

  /// True on a collector's or junk shop's phone when they sent an offer but
  /// the household chose someone else or closed the post. The post stays
  /// visible to them, but new offers are not possible.
  bool takenByOther = false;
  String? privateDetailsError;

  String get quantityLabel =>
      '${quantity % 1 == 0 ? quantity.toInt() : quantity} $unit';

  String get displayHouseholdName => anonymous && status != PostStatus.accepted
      ? 'Anonymous household'
      : householdName;

  /// Rounded to ~1 km so collectors cannot see the exact house before accepting.
  LatLng get approxLocation => LatLng(
    (location.latitude * 100).round() / 100,
    (location.longitude * 100).round() / 100,
  );

  PriceOffer? get acceptedOffer {
    for (final o in offers) {
      if (o.id == acceptedOfferId) return o;
    }
    return null;
  }

  PriceOffer? offerBy(String username) {
    PriceOffer? found;
    for (final o in offers) {
      if (o.collectorUsername == username) found = o; // latest wins
    }
    return found;
  }
}

class SukiContact {
  SukiContact({
    required this.id,
    required this.ownerUsername,
    required this.name,
    required this.phone,
    this.address = '',
    this.linkedUsername,
    DateTime? addedAt,
  }) : addedAt = addedAt ?? DateTime.now();

  final String id;
  final String ownerUsername;
  final String name;
  final String phone;
  final String address;
  final String? linkedUsername;
  final DateTime addedAt;

  bool matches(String username, String otherPhone) =>
      (linkedUsername != null && linkedUsername == username) ||
      (phone.trim().isNotEmpty && phone.trim() == otherPhone.trim());
}

class AppNotification {
  AppNotification({
    required this.id,
    required this.toUsername,
    required this.message,
    this.postId,
    DateTime? sentAt,
  }) : sentAt = sentAt ?? DateTime.now();

  final String id;
  final String toUsername;
  final String message;
  final String? postId;
  final DateTime sentAt;
  bool read = false;
}

class DirectMessage {
  DirectMessage({
    required this.id,
    required this.fromUsername,
    required this.fromName,
    required this.toUsername,
    required this.text,
    this.photoUrl,
    this.read = false,
    DateTime? sentAt,
  }) : sentAt = sentAt ?? DateTime.now();

  final String id;
  final String fromUsername;
  final String fromName;
  final String toUsername;
  final String text;
  final String? photoUrl;
  bool read;
  final DateTime sentAt;
}

class PostMessage {
  PostMessage({
    required this.id,
    required this.postId,
    required this.fromUsername,
    required this.fromName,
    required this.toUsername,
    required this.text,
    this.photoUrl,
    this.read = false,
    DateTime? sentAt,
  }) : sentAt = sentAt ?? DateTime.now();

  final String id;
  final String postId;
  final String fromUsername;
  final String fromName;
  final String toUsername;
  final String text;
  final String? photoUrl;
  bool read;
  final DateTime sentAt;
}

// ---------- formatting helpers ----------
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String fmtDate(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

String fmtTime(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour >= 12 ? 'PM' : 'AM'}';
}

String fmtDateTime(DateTime d) => '${fmtDate(d)}, ${fmtTime(d)}';

String fmtKm(double km) =>
    km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(1)} km';

String fmtMoney(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
