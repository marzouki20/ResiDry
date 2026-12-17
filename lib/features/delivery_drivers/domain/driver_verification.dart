/// Where a driver's application stands. Stored in Firestore at
/// `drivers/{uid}.verification.status`.
enum VerificationStatus {
  /// Onboarding not submitted yet.
  none('none'),

  /// Submitted, waiting for an administrator.
  pending('pending'),

  /// Checked by an administrator: the driver can take missions.
  approved('approved'),

  /// Refused: the driver must fix the listed documents and resubmit.
  rejected('rejected');

  const VerificationStatus(this.id);

  final String id;

  static VerificationStatus fromId(Object? id) {
    for (final status in values) {
      if (status.id == id) return status;
    }
    return none;
  }
}

/// The driver's application as stored in `drivers/{uid}`.
class DriverVerification {
  const DriverVerification({
    required this.status,
    this.rejections = const {},
    this.note,
    this.submission,
  });

  static const none = DriverVerification(status: VerificationStatus.none);

  /// Key used in [rejections] for a problem with the entered values
  /// rather than with one photo.
  static const detailsKey = 'vehicle_details';

  final VerificationStatus status;

  /// Reasons given by the administrator, keyed by document key
  /// (`id_card_front`, …) or [detailsKey].
  final Map<String, String> rejections;

  /// Optional message from the administrator.
  final String? note;

  /// The submitted onboarding draft, used to let a rejected driver fix
  /// only what was refused.
  final Map<String, dynamic>? submission;

  factory DriverVerification.fromDriverDoc(Map<String, dynamic>? data) {
    if (data == null) return none;
    final verification = data['verification'];
    if (verification is! Map) {
      // Drivers activated before document checks existed stay active.
      return data['onboarding_completed'] == true
          ? const DriverVerification(status: VerificationStatus.approved)
          : none;
    }
    final rawReasons = verification['rejections'];
    final submission = verification['submission'];
    return DriverVerification(
      status: VerificationStatus.fromId(verification['status']),
      rejections: rawReasons is Map
          ? {
              for (final entry in rawReasons.entries)
                if (entry.value is String && (entry.value as String).isNotEmpty)
                  '${entry.key}': entry.value as String,
            }
          : const {},
      note: verification['note'] as String?,
      submission: submission is Map
          ? Map<String, dynamic>.from(submission)
          : null,
    );
  }
}
