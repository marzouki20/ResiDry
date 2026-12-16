import 'package:cloud_firestore/cloud_firestore.dart';

class AssociationRequest {
  const AssociationRequest({
    required this.id,
    required this.residentUid,
    required this.residentName,
    required this.residenceId,
    required this.apartmentId,
    required this.status,
    this.reason,
    this.createdAt,
    this.reviewedAt,
  });

  final String id;
  final String residentUid;
  final String residentName;
  final String residenceId;
  final String apartmentId;
  final String status;
  final String? reason;
  final DateTime? createdAt;
  final DateTime? reviewedAt;

  factory AssociationRequest.fromMap(String id, Map<String, dynamic> map) =>
      AssociationRequest(
        id: id,
        residentUid: map['residentUid'] as String? ?? '',
        residentName: map['residentName'] as String? ?? '',
        residenceId: map['residenceId'] as String? ?? '',
        apartmentId: map['apartmentId'] as String? ?? '',
        status: map['status'] as String? ?? 'pending',
        reason: map['reason'] as String?,
        createdAt: (map['createdAt'] as Timestamp?)?.toDate(),
        reviewedAt: (map['reviewedAt'] as Timestamp?)?.toDate(),
      );
}
