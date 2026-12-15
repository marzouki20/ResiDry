import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../database/firebase_connection.dart';
import '../presentation/widgets/casier_components.dart';

class LockerRepository {
  LockerRepository._();

  // Firebase is initialized by main.dart in production. Keeping a small local
  // fallback lets the demonstration interface remain usable before Firebase is
  // configured (and keeps UI tests independent from a live backend).
  static final _offlineLockers = demoLockers.map(_copy).toList();

  static bool get _firebaseIsInitialized => Firebase.apps.isNotEmpty;

  static FirebaseFirestore get _firestore => FirebaseConnection.firestore;

  static Future<List<LockerRecord>> list() async {
    if (!_firebaseIsInitialized) {
      return _offlineLockers.map(_copy).toList();
    }
    final rows = await _firestore
        .collection('lockers')
        .orderBy(FieldPath.documentId)
        .get();
    final users = await _firestore.collection('users').get();
    final namesById = <String, String>{
      for (final user in users.docs)
        user.id: user.data()['username'] as String? ?? 'Non attribué',
    };

    return rows.docs.map((row) {
      final data = row.data();
      return LockerRecord(
        id: row.id,
        resident: data['resident_id'] == null
            ? 'Non attribué'
            : namesById[data['resident_id'].toString()] ?? 'Non attribué',
        apartment: data['apartment'] as String? ?? '',
        maxWeight: (data['max_weight_kg'] as num?)?.toDouble() ?? 10,
        lockerType: data['locker_type'] as String? ?? 'Standard',
        climateMonitoring: data['climate_monitoring'] as bool? ?? true,
        rfidEnabled: data['rfid_enabled'] as bool? ?? true,
        electronicLock: data['electronic_lock'] as bool? ?? true,
        weight: (data['weight_kg'] as num?)?.toDouble() ?? 0,
        temperature: (data['temperature_c'] as num?)?.round() ?? 0,
        humidity: (data['humidity_pct'] as num?)?.round() ?? 0,
        doorOpen: data['door_open'] as bool? ?? false,
        locked: data['locked'] as bool? ?? true,
        connected: data['connected'] as bool? ?? false,
        status: _uiStatus(data['status'] as String?),
      );
    }).toList();
  }

  static Future<void> save(LockerRecord locker) async {
    if (!_firebaseIsInitialized) {
      final index = _offlineLockers.indexWhere((item) => item.id == locker.id);
      if (index == -1) {
        _offlineLockers.add(_copy(locker));
      } else {
        _offlineLockers[index] = _copy(locker);
      }
      return;
    }
    String? residentId;
    if (locker.resident != 'Non attribué') {
      final users = await _firestore
          .collection('users')
          .where('username', isEqualTo: locker.resident)
          .limit(1)
          .get();
      residentId = users.docs.isEmpty ? null : users.docs.first.id;
    }

    await _firestore.collection('lockers').doc(locker.id).set({
      'resident_id': residentId,
      'apartment': locker.apartment,
      'max_weight_kg': locker.maxWeight,
      'locker_type': locker.lockerType,
      'climate_monitoring': locker.climateMonitoring,
      'rfid_enabled': locker.rfidEnabled,
      'electronic_lock': locker.electronicLock,
      'weight_kg': locker.weight,
      'temperature_c': locker.temperature,
      'humidity_pct': locker.humidity,
      'door_open': locker.doorOpen,
      'locked': locker.locked,
      'connected': locker.connected,
      'status': _databaseStatus(locker.status),
      'lastSeenAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> delete(String id) {
    if (!_firebaseIsInitialized) {
      _offlineLockers.removeWhere((locker) => locker.id == id);
      return Future.value();
    }
    return _firestore.collection('lockers').doc(id).delete();
  }

  static LockerRecord _copy(LockerRecord locker) => LockerRecord(
    id: locker.id,
    resident: locker.resident,
    apartment: locker.apartment,
    maxWeight: locker.maxWeight,
    lockerType: locker.lockerType,
    climateMonitoring: locker.climateMonitoring,
    rfidEnabled: locker.rfidEnabled,
    electronicLock: locker.electronicLock,
    weight: locker.weight,
    temperature: locker.temperature,
    humidity: locker.humidity,
    doorOpen: locker.doorOpen,
    locked: locker.locked,
    connected: locker.connected,
    status: locker.status,
  );

  static String _databaseStatus(String status) => switch (status) {
    'Disponible' => 'available',
    'Maintenance' => 'maintenance',
    'Hors ligne' => 'offline',
    'Anomalie' => 'maintenance',
    _ => 'occupied',
  };

  static String _uiStatus(String? status) => switch (status) {
    'available' => 'Disponible',
    'maintenance' => 'Maintenance',
    'offline' => 'Hors ligne',
    'reserved' => 'Réservé',
    _ => 'Normal',
  };
}
