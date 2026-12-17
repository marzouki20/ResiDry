import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../database/firebase_connection.dart';
import '../domain/driver_onboarding_draft.dart';
import '../domain/service_zone.dart';
import '../domain/zone_change_request.dart';

/// What the driver space shows about the zone.
class DriverZoneState {
  const DriverZoneState({this.zone, this.vehicle, this.request});

  /// The zone missions are matched against (approved).
  final ServiceZone? zone;
  final VehicleType? vehicle;
  final ZoneChangeRequest? request;

  static DriverZoneState fromDriverDoc(Map<String, dynamic>? data) {
    if (data == null) return const DriverZoneState();
    return DriverZoneState(
      zone: ServiceZone.fromMap(data['service_zone']),
      vehicle: VehicleType.fromId(data['vehicle_type'] as String?),
      request: ZoneChangeRequest.fromMap(data[ZoneChangeRequest.field]),
    );
  }
}

/// Zone changes after activation: the driver asks, an administrator
/// approves or refuses. The approved zone only changes on approval.
class DriverZoneRepository {
  const DriverZoneRepository();

  bool get available =>
      Firebase.apps.isNotEmpty && FirebaseConnection.auth.currentUser != null;

  CollectionReference<Map<String, dynamic>> get _drivers =>
      FirebaseConnection.firestore.collection('drivers');

  // ------------------------------------------------------------- Driver

  Stream<DriverZoneState> watchMine() {
    if (!available) return Stream.value(const DriverZoneState());
    final uid = FirebaseConnection.auth.currentUser!.uid;
    return _drivers
        .doc(uid)
        .snapshots()
        .map((doc) => DriverZoneState.fromDriverDoc(doc.data()));
  }

  Future<void> requestChange(ServiceZone zone) {
    final uid = FirebaseConnection.auth.currentUser!.uid;
    return _drivers.doc(uid).update({
      ZoneChangeRequest.field: {
        'zone': zone.toMap(),
        'status': ZoneChangeStatus.pending.id,
        'requested_at': FieldValue.serverTimestamp(),
      },
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  Future<void> cancelRequest() {
    final uid = FirebaseConnection.auth.currentUser!.uid;
    return _drivers.doc(uid).update({
      ZoneChangeRequest.field: FieldValue.delete(),
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  // ------------------------------------------------------ Administrator

  /// Drivers waiting for a zone decision, oldest request first.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> pendingChanges() {
    return _drivers
        .where(
          '${ZoneChangeRequest.field}.status',
          isEqualTo: ZoneChangeStatus.pending.id,
        )
        .snapshots()
        .map((snapshot) {
          DateTime at(QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
              ZoneChangeRequest.fromMap(doc.data()[ZoneChangeRequest.field])
                  ?.requestedAt ??
              DateTime(2100);
          return snapshot.docs.toList()..sort((a, b) => at(a).compareTo(at(b)));
        });
  }

  Future<void> approve(String uid, ServiceZone zone) {
    return _drivers.doc(uid).update({
      'service_zone': zone.toMap(),
      '${ZoneChangeRequest.field}.status': ZoneChangeStatus.approved.id,
      '${ZoneChangeRequest.field}.reviewed_at': FieldValue.serverTimestamp(),
      '${ZoneChangeRequest.field}.reviewed_by':
          FirebaseConnection.auth.currentUser?.uid,
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  Future<void> reject(String uid, String reason) {
    return _drivers.doc(uid).update({
      '${ZoneChangeRequest.field}.status': ZoneChangeStatus.rejected.id,
      '${ZoneChangeRequest.field}.reason': reason,
      '${ZoneChangeRequest.field}.reviewed_at': FieldValue.serverTimestamp(),
      '${ZoneChangeRequest.field}.reviewed_by':
          FirebaseConnection.auth.currentUser?.uid,
      'updated_at': FieldValue.serverTimestamp(),
    });
  }
}
