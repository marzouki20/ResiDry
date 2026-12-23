import 'laundry_item.dart';

class LaundryStatusChange {
  const LaundryStatusChange({
    required this.id,
    required this.laundryId,
    required this.oldStatus,
    required this.newStatus,
    required this.changedByUserId,
    required this.changedAt,
  });

  final String id;

  final String laundryId;
  final LaundryStatus? oldStatus;
  final LaundryStatus newStatus;

  /// Firebase uid of the author; null when only the date is loaded.
  final String? changedByUserId;
  final DateTime changedAt;
}
