import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// What went wrong during a mission. Stored as the [id].
enum IncidentType {
  casierBloque(
    'casier_bloque',
    'Casier bloqué',
    'Le casier ne s’ouvre pas ou ne se ferme pas.',
    Icons.lock_reset_rounded,
  ),
  residentAbsent(
    'resident_absent',
    'Résident absent',
    'Personne pour remettre ou récupérer le linge.',
    Icons.person_off_outlined,
  ),
  lingeEndommage(
    'linge_endommage',
    'Linge endommagé',
    'Sac déchiré, linge taché, mouillé ou abîmé.',
    Icons.dry_cleaning_outlined,
  ),
  vehiculePanne(
    'vehicule_panne',
    'Véhicule en panne',
    'Crevaison, panne, accident…',
    Icons.car_crash_outlined,
  ),
  autre('autre', 'Autre', 'Tout autre problème.', Icons.more_horiz_rounded);

  const IncidentType(this.id, this.label, this.hint, this.icon);

  final String id;
  final String label;
  final String hint;
  final IconData icon;

  static IncidentType fromId(Object? id) =>
      values.firstWhere((t) => t.id == id, orElse: () => IncidentType.autre);
}

/// Follow-up of an incident; the driver creates it as [signale], the
/// administration moves it on.
enum IncidentStatus {
  signale('signale', 'Signalé'),
  enCours('en_cours', 'En cours de traitement'),
  resolu('resolu', 'Résolu');

  const IncidentStatus(this.id, this.label);

  final String id;
  final String label;

  static IncidentStatus fromId(Object? id) => values.firstWhere(
    (s) => s.id == id,
    orElse: () => IncidentStatus.signale,
  );
}

/// A problem reported by a driver on a mission, in `incidents/{id}`.
class Incident {
  const Incident({
    required this.id,
    required this.missionId,
    required this.driverId,
    required this.type,
    required this.description,
    this.photoUrl,
    this.status = IncidentStatus.signale,
    this.createdAt,
    this.lockerId,
    this.residentName,
    this.ai,
  });

  final String id;
  final String missionId;
  final String driverId;
  final IncidentType type;
  final String description;

  /// Download URL of the photo in Firebase Storage, if one was taken.
  final String? photoUrl;
  final IncidentStatus status;

  /// Null until the server has written its timestamp.
  final DateTime? createdAt;

  /// Copied from the mission so the list needs no extra read.
  final String? lockerId;
  final String? residentName;

  /// The AI's analysis when the driver asked for it (`ai` map: severity,
  /// actions, photo check...).
  final Map<String, dynamic>? ai;

  /// Severity estimated by the AI, or null.
  String? get aiSeverity => ai?['severity'] as String?;

  factory Incident.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      Incident.fromMap(doc.id, doc.data() ?? const {});

  factory Incident.fromMap(String id, Map<String, dynamic> data) => Incident(
    id: id,
    missionId: data['mission_id'] as String? ?? '',
    driverId: data['driver_id'] as String? ?? '',
    type: IncidentType.fromId(data['type']),
    description: data['description'] as String? ?? '',
    photoUrl: data['photo_url'] as String?,
    status: IncidentStatus.fromId(data['status']),
    createdAt: (data['created_at'] as Timestamp?)?.toDate(),
    lockerId: data['locker_id'] as String?,
    residentName: data['resident_name'] as String?,
    ai: data['ai'] is Map ? Map<String, dynamic>.from(data['ai'] as Map) : null,
  );

  /// Fields written on creation; `created_at` is the server time.
  Map<String, dynamic> toMap() => {
    'mission_id': missionId,
    'driver_id': driverId,
    'type': type.id,
    'description': description,
    'photo_url': photoUrl,
    'status': status.id,
    'created_at': createdAt == null
        ? FieldValue.serverTimestamp()
        : Timestamp.fromDate(createdAt!),
    'locker_id': lockerId,
    'resident_name': residentName,
    'ai': ?ai,
  };
}
