import 'service_zone.dart';

enum ZoneChangeStatus {
  pending('pending'),
  approved('approved'),
  rejected('rejected');

  const ZoneChangeStatus(this.id);
  final String id;

  static ZoneChangeStatus? fromId(Object? id) {
    for (final status in values) {
      if (status.id == id) return status;
    }
    return null;
  }
}

/// A driver's request to move their service zone, stored as the
/// `zone_change_request` map of `drivers/{uid}`.
///
/// The current zone stays active until an administrator approves the
/// request, like any change of a verified professional profile.
class ZoneChangeRequest {
  const ZoneChangeRequest({
    required this.zone,
    required this.status,
    this.reason,
    this.requestedAt,
    this.reviewedAt,
  });

  static const field = 'zone_change_request';

  final ServiceZone zone;
  final ZoneChangeStatus status;

  /// Why the administrator refused, shown to the driver.
  final String? reason;
  final DateTime? requestedAt;
  final DateTime? reviewedAt;

  bool get pending => status == ZoneChangeStatus.pending;

  static ZoneChangeRequest? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final zone = ServiceZone.fromMap(raw['zone']);
    final status = ZoneChangeStatus.fromId(raw['status']);
    if (zone == null || status == null) return null;
    return ZoneChangeRequest(
      zone: zone,
      status: status,
      reason: raw['reason'] as String?,
      requestedAt: _date(raw['requested_at']),
      reviewedAt: _date(raw['reviewed_at']),
    );
  }

  /// Firestore Timestamp, DateTime or null, without importing Firestore.
  static DateTime? _date(Object? value) {
    if (value is DateTime) return value;
    try {
      return (value as dynamic)?.toDate() as DateTime?;
    } catch (_) {
      return null;
    }
  }
}
