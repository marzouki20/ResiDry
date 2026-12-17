import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../database/firebase_connection.dart';
import '../models/mission.dart';

/// Thrown when a status change skips a step or touches a finished mission.
class InvalidMissionTransition implements Exception {
  const InvalidMissionTransition(this.from, this.to);

  final MissionStatus from;
  final MissionStatus to;

  @override
  String toString() =>
      'Passage impossible de « ${from.label} » à « ${to.label} ».';
}

/// Reads and updates `missions/{id}`.
class MissionRepository {
  MissionRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseConnection.firestore;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _missions =>
      _firestore.collection('missions');

  /// The driver's missions whose time window starts on [date] (local day),
  /// sorted by start time then priority.
  ///
  /// Only `driver_id` is filtered on the server, which needs no composite
  /// index and matches the security rule; the day is filtered here. If the
  /// history grows large, add a composite index (driver_id ASC,
  /// time_window_start ASC) and move the date range into the query.
  Stream<List<Mission>> streamMissionsForDriver(String uid, DateTime date) {
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    return _missions.where('driver_id', isEqualTo: uid).snapshots().map((
      snapshot,
    ) {
      final missions =
          snapshot.docs
              .map(Mission.fromFirestore)
              .where(
                (m) =>
                    !m.timeWindowStart.isBefore(dayStart) &&
                    m.timeWindowStart.isBefore(dayEnd),
              )
              .toList()
            ..sort((a, b) {
              final byTime = a.timeWindowStart.compareTo(b.timeWindowStart);
              return byTime != 0
                  ? byTime
                  : b.priority.index.compareTo(a.priority.index);
            });
      return missions;
    });
  }

  /// One mission, live; null when it does not exist (or was deleted).
  Stream<Mission?> streamMission(String id) => _missions
      .doc(id)
      .snapshots()
      .map((doc) => doc.exists ? Mission.fromFirestore(doc) : null);

  /// All the driver's missions, oldest time window first. The list screen
  /// splits them into today / upcoming / finished.
  Stream<List<Mission>> streamAllMissionsForDriver(String uid) => _missions
      .where('driver_id', isEqualTo: uid)
      .snapshots()
      .map(
        (snapshot) =>
            snapshot.docs.map(Mission.fromFirestore).toList()
              ..sort((a, b) => a.timeWindowStart.compareTo(b.timeWindowStart)),
      );

  /// Moves mission [id] to [status], one step at a time (or cancelled),
  /// and writes the server time of that step (`accepted_at`, `started_at`,
  /// `arrived_at`, `completed_at` or `cancelled_at`).
  ///
  /// Cancelling needs a [cancelReason]; throws [ArgumentError] without one
  /// and [InvalidMissionTransition] when the step is not allowed.
  Future<void> updateStatus(
    String id,
    MissionStatus status, {
    String? cancelReason,
  }) {
    final reason = cancelReason?.trim() ?? '';
    if (status == MissionStatus.annulee && reason.isEmpty) {
      throw ArgumentError.value(
        cancelReason,
        'cancelReason',
        'Le motif d’annulation est obligatoire.',
      );
    }
    final ref = _missions.doc(id);
    return _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) {
        throw StateError('Mission $id introuvable.');
      }
      final current = MissionStatus.fromId(snapshot.data()!['status']);
      if (!current.canMoveTo(status)) {
        throw InvalidMissionTransition(current, status);
      }
      transaction.update(ref, {
        'status': status.id,
        ?Mission.timestampField(status): FieldValue.serverTimestamp(),
        if (status == MissionStatus.annulee) 'cancel_reason': reason,
        'updated_at': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Debug only: four missions today for [uid], marked `is_test`, with
  /// lockers spread 1–3 km around [centerLat], [centerLng] (Tunis by
  /// default) so the map has a route to draw.
  ///
  /// [describe] may give a readable address for a point (e.g. reverse
  /// geocoding); it is called once per place, one after the other.
  Future<void> createTestMissions(
    String uid, {
    DateTime? now,
    double centerLat = 36.8065,
    double centerLng = 10.1815,
    Future<String?> Function(double lat, double lng)? describe,
  }) async {
    final today = now ?? DateTime.now();
    DateTime at(int hour, [int minute = 0]) =>
        DateTime(today.year, today.month, today.day, hour, minute);

    // Offsets in degrees (~1 km ≈ 0.009° of latitude).
    const offsets = [
      (0.010, 0.006),
      (0.018, -0.010),
      (-0.006, -0.020),
      (-0.016, 0.012),
    ];
    final missions = [
      (
        MissionType.collecte,
        'Sarra Ben Ali',
        'B-204',
        'locker-A1',
        at(9),
        at(10),
        MissionPriority.normale,
      ),
      (
        MissionType.livraison,
        'Youssef Trabelsi',
        'A-012',
        'locker-A3',
        at(11),
        at(12),
        MissionPriority.haute,
      ),
      (
        MissionType.collecte,
        'Amira Gharbi',
        'C-307',
        'locker-B2',
        at(14),
        at(15, 30),
        MissionPriority.normale,
      ),
      (
        MissionType.livraison,
        'Mehdi Jaziri',
        'B-118',
        'locker-B4',
        at(17),
        at(18),
        MissionPriority.urgente,
      ),
    ];

    const residences = [
      ('Résidence Les Jasmins', 'Hall bloc B, rez-de-chaussée'),
      ('Résidence El Yasmine', 'Entrée principale, à gauche'),
      ('Résidence Le Lac Bleu', 'Parking -1, près de l’ascenseur'),
      ('Résidence Carthage Garden', 'Local casiers, bloc C'),
    ];
    // One laundry company for the whole day, ~1.5 km from the center.
    const laundryName = 'Blanchisserie Express (test)';
    final laundryLat = centerLat - 0.011;
    final laundryLng = centerLng + 0.009;

    Future<String?> address(double lat, double lng) async {
      if (describe == null) return null;
      try {
        return await describe(lat, lng);
      } catch (_) {
        return null;
      }
    }

    final laundryAddress = await address(laundryLat, laundryLng);
    final batch = _firestore.batch();
    for (var i = 0; i < missions.length; i++) {
      final (type, name, apartment, locker, start, end, priority) = missions[i];
      final (dLat, dLng) = offsets[i];
      final (residence, lockerPlace) = residences[i];
      final lat = centerLat + dLat;
      final lng = centerLng + dLng;
      batch.set(
        _missions.doc(),
        Mission(
          id: '',
          driverId: uid,
          type: type,
          status: MissionStatus.assignee,
          lockerId: locker,
          residenceId: 'residence-test',
          residentName: name,
          apartment: apartment,
          timeWindowStart: start,
          timeWindowEnd: end,
          priority: priority,
          latitude: lat,
          longitude: lng,
          residenceName: residence,
          residenceAddress: await address(lat, lng),
          lockerLocation: lockerPlace,
          laundryName: laundryName,
          laundryAddress: laundryAddress,
          laundryLatitude: laundryLat,
          laundryLongitude: laundryLng,
          isTest: true,
        ).toMap(),
      );
    }
    await batch.commit();
  }
}
