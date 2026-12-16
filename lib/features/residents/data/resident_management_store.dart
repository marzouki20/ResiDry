import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../../data/firebase_data_store.dart';
import '../../../database/firebase_connection.dart';
import 'resident_management_models.dart';
import 'association_request.dart';

class ResidentManagementStore {
  ResidentManagementStore._();

  static final _firestore = FirebaseConnection.firestore;

  static String describeError(String operation, Object error) {
    if (error is FirebaseException) {
      final detail = error.message == null || error.message!.isEmpty
          ? ''
          : ': ${error.message}';
      return '$operation failed [${error.code}]$detail';
    }
    return '$operation failed: $error';
  }

  static Future<T> _diagnosed<T>({
    required String operation,
    required String target,
    required Future<T> Function() action,
  }) async {
    try {
      return await action();
    } catch (error) {
      if (error is FirebaseException) {
        debugPrint(
          '[resident-firestore] operation=$operation target=$target '
          'code=${error.code}',
        );
      }
      rethrow;
    }
  }

  static Future<void> _requireAdmin() async {
    final user = FirebaseConnection.auth.currentUser;
    if (user == null) throw StateError('You must be signed in.');
    if (!await FirebaseDataStore.hasResidentAdminClaim()) {
      throw StateError(
        'Only administrators can manage residences and apartments.',
      );
    }
  }

  static Future<String> _currentResidentUid() async {
    final user = FirebaseConnection.auth.currentUser;
    if (user == null) throw StateError('You must be signed in.');
    return user.uid;
  }

  static Future<List<ManagedResidence>> listActiveResidences() async {
    return _diagnosed(
      operation: 'USER list active residences',
      target: 'residences where status=active',
      action: () async {
        await _currentResidentUid();
        final snapshot = await _firestore
            .collection('residences')
            .where('status', isEqualTo: 'active')
            .get();
        return snapshot.docs
            .map((doc) => ManagedResidence.fromMap(doc.id, doc.data()))
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
      },
    );
  }

  static Future<List<ManagedApartment>> listAvailableApartments(
    String residenceId,
  ) async {
    return _diagnosed(
      operation: 'USER list apartment metadata',
      target: 'apartmentMetadata where residenceId=<selected>',
      action: () async {
        await _currentResidentUid();
        final snapshot = await _firestore
            .collection('apartmentMetadata')
            .where('residenceId', isEqualTo: residenceId)
            .get();
        return snapshot.docs
            .map((doc) => ApartmentMetadata.fromMap(doc.id, doc.data()))
            .where((metadata) => metadata.isAvailable)
            .map(
              (metadata) => ManagedApartment(
                id: metadata.id,
                residenceId: metadata.residenceId,
                number: metadata.number,
                floor: metadata.floor,
                capacity: metadata.capacity,
                residentIds: const [],
              ),
            )
            .toList()
          ..sort(
            (a, b) => a.number.toLowerCase().compareTo(b.number.toLowerCase()),
          );
      },
    );
  }

  static Future<List<ManagedApartment>> listMyApartments() async {
    return _diagnosed(
      operation: 'USER load assigned apartment',
      target: 'users/<self> then apartmentMetadata/<assigned>',
      action: () async {
        final uid = await _currentResidentUid();
        final profile = (await _firestore.collection('users').doc(uid).get())
            .data();
        final apartmentId = profile?['apartmentId'] as String?;
        final residenceId = profile?['residenceId'] as String?;
        if (apartmentId == null || residenceId == null || apartmentId.isEmpty) {
          return const [];
        }
        final snapshot = await _firestore
            .collection('apartmentMetadata')
            .doc(apartmentId)
            .get();
        final data = snapshot.data();
        if (data == null || data['residenceId'] != residenceId) {
          return const [];
        }
        final metadata = ApartmentMetadata.fromMap(apartmentId, data);
        return [
          ManagedApartment(
            id: metadata.id,
            residenceId: metadata.residenceId,
            number: metadata.number,
            floor: metadata.floor,
            capacity: metadata.capacity,
            residentIds: const [],
          ),
        ];
      },
    );
  }

  static Future<List<AssociationRequest>> listMyAssociationRequests() async {
    return _diagnosed(
      operation: 'USER list association requests',
      target: 'associationRequests where residentUid=<self>',
      action: () async {
        final uid = await _currentResidentUid();
        final snapshot = await _firestore
            .collection('associationRequests')
            .where('residentUid', isEqualTo: uid)
            .get();
        return snapshot.docs
            .map((doc) => AssociationRequest.fromMap(doc.id, doc.data()))
            .toList()
          ..sort(
            (a, b) => (b.createdAt ?? DateTime(1970)).compareTo(
              a.createdAt ?? DateTime(1970),
            ),
          );
      },
    );
  }

  static Future<void> createAssociationRequest({
    required String residenceId,
    required String apartmentId,
  }) async {
    await _diagnosed<void>(
      operation: 'USER create association request',
      target: 'associationRequests add',
      action: () async {
        final uid = await _currentResidentUid();
        final pending = await _firestore
            .collection('associationRequests')
            .where('residentUid', isEqualTo: uid)
            .where('status', isEqualTo: 'pending')
            .limit(1)
            .get();
        if (pending.docs.isNotEmpty) {
          throw StateError('You already have a pending association request.');
        }
        final profile =
            (await _firestore.collection('users').doc(uid).get()).data() ?? {};
        final residentName = [profile['firstName'], profile['lastName']]
            .whereType<String>()
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .join(' ');
        await _firestore.collection('associationRequests').add({
          'residentUid': uid,
          'residentName': residentName,
          'residenceId': residenceId,
          'apartmentId': apartmentId,
          'status': 'pending',
          'createdAt': FieldValue.serverTimestamp(),
        });
      },
    );
  }

  static Future<List<ManagedResidence>> listResidences() async {
    await _requireAdmin();
    final snapshot = await _firestore.collection('residences').get();
    return snapshot.docs
        .map((doc) => ManagedResidence.fromMap(doc.id, doc.data()))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  static Future<ManagedResidence> saveResidence(
    ManagedResidence residence,
  ) async {
    await _requireAdmin();
    final reference = residence.id.isEmpty
        ? _firestore.collection('residences').doc()
        : _firestore.collection('residences').doc(residence.id);
    await reference.set(residence.toMap(), SetOptions(merge: true));
    return residence.copyWith(id: reference.id);
  }

  static Future<void> deleteResidence(String id) async {
    await _requireAdmin();
    final apartments = await _firestore
        .collection('apartments')
        .where('residenceId', isEqualTo: id)
        .limit(1)
        .get();
    if (apartments.docs.isNotEmpty) {
      throw StateError(
        'Remove the apartments assigned to this residence first.',
      );
    }
    await _firestore.collection('residences').doc(id).delete();
  }

  static Future<List<ManagedApartment>> listApartments() async {
    await _requireAdmin();
    final snapshot = await _firestore.collection('apartments').get();
    return snapshot.docs
        .map((doc) => ManagedApartment.fromMap(doc.id, doc.data()))
        .toList()
      ..sort(
        (a, b) => a.number.toLowerCase().compareTo(b.number.toLowerCase()),
      );
  }

  static Future<int> occupancyForResidence(String residenceId) async {
    await _requireAdmin();
    final snapshot = await _firestore
        .collection('apartments')
        .where('residenceId', isEqualTo: residenceId)
        .get();
    return snapshot.docs.fold<int>(
      0,
      (total, doc) =>
          total + ManagedApartment.fromMap(doc.id, doc.data()).occupancy,
    );
  }

  static Future<void> saveApartment(ManagedApartment apartment) async {
    await _requireAdmin();
    final reference = apartment.id.isEmpty
        ? _firestore.collection('apartments').doc()
        : _firestore.collection('apartments').doc(apartment.id);
    final metadataReference = _firestore
        .collection('apartmentMetadata')
        .doc(reference.id);
    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(reference);
      final residentIds = existing.exists
          ? ManagedApartment.fromMap(
              reference.id,
              existing.data() ?? {},
            ).residentIds
          : apartment.residentIds;
      final saved = ManagedApartment(
        id: reference.id,
        residenceId: apartment.residenceId,
        number: apartment.number,
        floor: apartment.floor,
        capacity: apartment.capacity,
        residentIds: residentIds,
      );
      transaction.set(reference, saved.toMap(), SetOptions(merge: true));
      transaction.set(
        metadataReference,
        ApartmentMetadata.fromApartment(saved).toMap(),
      );
    });
  }

  static Future<void> deleteApartment(String id) async {
    await _requireAdmin();
    await _firestore.runTransaction((transaction) async {
      transaction.delete(_firestore.collection('apartments').doc(id));
      transaction.delete(_firestore.collection('apartmentMetadata').doc(id));
    });
  }

  static Future<void> assignResident({
    required String apartmentId,
    required String residentUid,
  }) async {
    await _requireAdmin();
    await _firestore.runTransaction((transaction) async {
      final reference = _firestore.collection('apartments').doc(apartmentId);
      final snapshot = await transaction.get(reference);
      final apartment = ManagedApartment.fromMap(
        snapshot.id,
        snapshot.data() ?? {},
      );
      final residenceReference = _firestore
          .collection('residences')
          .doc(apartment.residenceId);
      final residenceSnapshot = await transaction.get(residenceReference);
      final residentReference = _firestore.collection('users').doc(residentUid);
      final residentSnapshot = await transaction.get(residentReference);
      if (!snapshot.exists ||
          !residenceSnapshot.exists ||
          !residentSnapshot.exists) {
        throw StateError('Residence or resident profile not found.');
      }
      if (apartment.residentIds.contains(residentUid)) return;
      if (apartment.occupancy >= apartment.capacity) {
        throw StateError('This apartment has reached its capacity.');
      }
      final updated = ManagedApartment(
        id: apartment.id,
        residenceId: apartment.residenceId,
        number: apartment.number,
        floor: apartment.floor,
        capacity: apartment.capacity,
        residentIds: [...apartment.residentIds, residentUid],
      );
      transaction.update(reference, {
        'residentIds': FieldValue.arrayUnion([residentUid]),
      });
      transaction.set(
        _firestore.collection('apartmentMetadata').doc(apartmentId),
        ApartmentMetadata.fromApartment(updated).toMap(),
      );
      transaction.update(residentReference, {
        'residenceId': apartment.residenceId,
        'apartmentId': apartmentId,
        'residenceName': residenceSnapshot.data()?['name'],
        'residenceAddress': residenceSnapshot.data()?['address'],
        'city': residenceSnapshot.data()?['city'],
        'apartmentNumber': apartment.number,
        'floor': apartment.floor,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<void> unassignResident({
    required String apartmentId,
    required String residentUid,
  }) async {
    await _requireAdmin();
    await _firestore.runTransaction((transaction) async {
      final reference = _firestore.collection('apartments').doc(apartmentId);
      final snapshot = await transaction.get(reference);
      if (!snapshot.exists) throw StateError('Apartment not found.');
      final apartment = ManagedApartment.fromMap(
        snapshot.id,
        snapshot.data() ?? {},
      );
      final residentReference = _firestore.collection('users').doc(residentUid);
      final residentSnapshot = await transaction.get(residentReference);
      final updated = ManagedApartment(
        id: apartment.id,
        residenceId: apartment.residenceId,
        number: apartment.number,
        floor: apartment.floor,
        capacity: apartment.capacity,
        residentIds: apartment.residentIds
            .where((id) => id != residentUid)
            .toList(),
      );
      transaction.update(reference, {
        'residentIds': FieldValue.arrayRemove([residentUid]),
      });
      transaction.set(
        _firestore.collection('apartmentMetadata').doc(apartmentId),
        ApartmentMetadata.fromApartment(updated).toMap(),
      );
      if (residentSnapshot.exists &&
          residentSnapshot.data()?['apartmentId'] == apartmentId) {
        transaction.update(residentReference, {
          'residenceId': '',
          'apartmentId': '',
          'residenceName': '',
          'residenceAddress': '',
          'city': '',
          'apartmentNumber': '',
          'floor': '',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  static Future<List<AssociationRequest>> listAssociationRequests() async {
    await _requireAdmin();
    final snapshot = await _firestore.collection('associationRequests').get();
    return snapshot.docs
        .map((doc) => AssociationRequest.fromMap(doc.id, doc.data()))
        .where((request) => request.status.toLowerCase() == 'pending')
        .toList();
  }

  static Future<void> reviewAssociationRequest({
    required String requestId,
    required String status,
  }) async {
    await _requireAdmin();
    if (status != 'approved' && status != 'rejected') {
      throw ArgumentError.value(
        status,
        'status',
        'Unsupported request status.',
      );
    }
    final user = FirebaseConnection.auth.currentUser;
    final requestReference = _firestore
        .collection('associationRequests')
        .doc(requestId);
    await _firestore.runTransaction((transaction) async {
      final requestSnapshot = await transaction.get(requestReference);
      final requestData = requestSnapshot.data();
      if (requestData == null) {
        throw StateError('The association request no longer exists.');
      }
      final request = AssociationRequest.fromMap(
        requestSnapshot.id,
        requestData,
      );
      if (request.status.toLowerCase() != 'pending') {
        throw StateError('This association request has already been reviewed.');
      }

      if (status == 'approved' &&
          request.apartmentId.isNotEmpty &&
          request.residentUid.isNotEmpty) {
        final apartmentReference = _firestore
            .collection('apartments')
            .doc(request.apartmentId);
        final apartmentSnapshot = await transaction.get(apartmentReference);
        final residenceReference = _firestore
            .collection('residences')
            .doc(request.residenceId);
        final residenceSnapshot = await transaction.get(residenceReference);
        final residentReference = _firestore
            .collection('users')
            .doc(request.residentUid);
        final apartment = ManagedApartment.fromMap(
          apartmentSnapshot.id,
          apartmentSnapshot.data() ?? {},
        );
        if (!apartmentSnapshot.exists ||
            apartment.residenceId != request.residenceId ||
            !residenceSnapshot.exists) {
          throw StateError(
            'The selected residence or apartment is no longer available.',
          );
        }
        if (!apartment.residentIds.contains(request.residentUid) &&
            apartment.occupancy >= apartment.capacity) {
          throw StateError('This apartment has reached its capacity.');
        }
        transaction.update(apartmentReference, {
          'residentIds': FieldValue.arrayUnion([request.residentUid]),
        });
        final updatedApartment = ManagedApartment(
          id: apartment.id,
          residenceId: apartment.residenceId,
          number: apartment.number,
          floor: apartment.floor,
          capacity: apartment.capacity,
          residentIds: apartment.residentIds.contains(request.residentUid)
              ? apartment.residentIds
              : [...apartment.residentIds, request.residentUid],
        );
        transaction.set(
          _firestore.collection('apartmentMetadata').doc(request.apartmentId),
          ApartmentMetadata.fromApartment(updatedApartment).toMap(),
        );
        final residence = ManagedResidence.fromMap(
          residenceSnapshot.id,
          residenceSnapshot.data() ?? {},
        );
        transaction.update(residentReference, {
          'residenceId': residence.id,
          'apartmentId': apartment.id,
          'residenceName': residence.name,
          'residenceAddress': residence.address,
          'city': residence.city,
          'apartmentNumber': apartment.number,
          'floor': apartment.floor,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      transaction.update(requestReference, {
        'status': status,
        'reviewedBy': user?.uid,
        'reviewedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static Future<Map<String, int>> counts() async {
    await _requireAdmin();
    final results = await Future.wait([
      _firestore.collection('users').get(),
      _firestore.collection('residences').get(),
      _firestore.collection('apartments').get(),
    ]);
    final residents = results[0].docs.where((doc) {
      final role = (doc.data()['role'] as String? ?? '').toLowerCase();
      return role == 'resident' || role == 'résident';
    }).length;
    return {
      'residents': residents,
      'residences': results[1].size,
      'apartments': results[2].size,
    };
  }
}
