import '../../domain/models/laundry_role.dart';
import '../../domain/models/laundry_complaint.dart';

class ComplaintInbox {
  ComplaintInbox({
    required this.role,
    required Iterable<LaundryComplaint> complaints,
    required Map<String, String> names,
  }) : complaints = List.unmodifiable(complaints),
       names = Map.unmodifiable(names);
  final LaundryRole role;
  final List<LaundryComplaint> complaints;
  final Map<String, String> names;
  int get unreadCount => complaints
      .where(
        (c) => role == LaundryRole.resident
            ? c.hasUnreadResponse
            : c.status == ComplaintStatus.submitted,
      )
      .length;
}

class ComplaintDetails {
  ComplaintDetails({
    required this.complaint,
    required this.role,
    required Iterable<ComplaintEvent> events,
    required Iterable<ComplaintPhoto> photos,
    required Map<String, String> names,
  }) : events = List.unmodifiable(events),
       photos = List.unmodifiable(photos),
       names = Map.unmodifiable(names);
  final LaundryComplaint complaint;
  final LaundryRole role;
  final List<ComplaintEvent> events;
  final List<ComplaintPhoto> photos;
  final Map<String, String> names;
}
