import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../database/firebase_connection.dart';
import '../models/incident.dart';
import 'driver_document_storage.dart';
import '../models/mission.dart';

/// Saves a local photo for incident [incidentId] and returns the value
/// stored in `photo_url`.
typedef PhotoUploader = Future<String> Function({
  required String driverId,
  required String incidentId,
  required File file,
});

/// Where incident photos go.
enum IncidentPhotoBackend {
  /// Compressed JPEG (< 900 KB) in `incident_photos/{incidentId}`. Works on
  /// the free Spark plan; `photo_url` is `firestore:incident_photos/{id}`.
  firestore,

  /// Firebase Storage at `incidents/{driverUid}/{incidentId}.jpg`; needs
  /// the Blaze plan. `photo_url` is the download URL.
  storage,
}

/// The photo could not be sent (Storage not enabled, rules, network…).
class IncidentPhotoUploadException implements Exception {
  const IncidentPhotoUploadException(this.code);

  final String code;

  String get message => switch (code) {
    'unauthorized' => 'Envoi de la photo refusé (règles Firebase Storage).',
    'permission-denied' => 'Envoi de la photo refusé (règles Firestore).',
    'unreadable' => 'Photo illisible. Reprenez la photo.',
    'bucket-not-found' ||
    'project-not-found' ||
    'object-not-found' => 'Firebase Storage n’est pas activé sur le projet.',
    'retry-limit-exceeded' ||
    'unavailable' => 'Connexion trop faible pour envoyer la photo. Réessayez.',
    _ => 'Envoi de la photo impossible ($code).',
  };

  @override
  String toString() => message;
}

/// Writes incidents to `incidents/{id}` and their photo with [backend].
class IncidentRepository {
  IncidentRepository({
    FirebaseFirestore? firestore,
    PhotoUploader? upload,
    this.backend = defaultBackend,
  }) : _firestore = firestore ?? FirebaseConnection.firestore,
       _customUpload = upload;

  /// Firestore while the project is on the free plan. Switch to
  /// [IncidentPhotoBackend.storage] once Firebase Storage is enabled.
  static const defaultBackend = IncidentPhotoBackend.firestore;

  static const _firestorePrefix = 'firestore:';

  final FirebaseFirestore _firestore;
  final PhotoUploader? _customUpload;
  final IncidentPhotoBackend backend;

  PhotoUploader get _upload =>
      _customUpload ??
      switch (backend) {
        IncidentPhotoBackend.firestore => _uploadToFirestore,
        IncidentPhotoBackend.storage => _uploadToStorage,
      };

  CollectionReference<Map<String, dynamic>> get _incidents =>
      _firestore.collection('incidents');

  /// Reports an incident on [mission]. The photo is sent first: if it
  /// fails, nothing is saved and the driver can retry.
  Future<Incident> report({
    required Mission mission,
    required IncidentType type,
    required String description,
    File? photo,
    Map<String, dynamic>? ai,
  }) async {
    final text = description.trim();
    if (text.isEmpty) {
      throw ArgumentError.value(
        description,
        'description',
        'La description est obligatoire.',
      );
    }
    final ref = _incidents.doc();
    String? photoUrl;
    if (photo != null) {
      try {
        photoUrl = await _upload(
          driverId: mission.driverId,
          incidentId: ref.id,
          file: photo,
        );
      } on FirebaseException catch (error) {
        throw IncidentPhotoUploadException(error.code);
      } on FormatException {
        throw const IncidentPhotoUploadException('unreadable');
      }
    }
    final incident = Incident(
      id: ref.id,
      missionId: mission.id,
      driverId: mission.driverId,
      type: type,
      description: text,
      photoUrl: photoUrl,
      lockerId: mission.lockerId,
      residentName: mission.residentName,
      ai: ai,
    );
    await ref.set(incident.toMap());
    return incident;
  }

  /// The driver's incidents, latest first.
  Stream<List<Incident>> streamMyIncidents(String driverId) => _incidents
      .where('driver_id', isEqualTo: driverId)
      .snapshots()
      .map((snapshot) => _sorted(snapshot.docs));

  /// Incidents of one mission (filtered on the driver too, as the
  /// security rules require).
  Stream<List<Incident>> streamForMission(String missionId, String driverId) =>
      _incidents
          .where('driver_id', isEqualTo: driverId)
          .where('mission_id', isEqualTo: missionId)
          .snapshots()
          .map((snapshot) => _sorted(snapshot.docs));

  static List<Incident> _sorted(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final far = DateTime(2100); // Pending server time: newest.
    return docs.map(Incident.fromFirestore).toList()
      ..sort((a, b) => (b.createdAt ?? far).compareTo(a.createdAt ?? far));
  }

  /// The image behind a `photo_url`, whatever the backend.
  Future<ImageProvider> photo(String photoUrl) async {
    if (!photoUrl.startsWith(_firestorePrefix)) return NetworkImage(photoUrl);
    final doc = await _firestore
        .doc(photoUrl.substring(_firestorePrefix.length))
        .get();
    final data = doc.data()?['data'];
    if (data is! Blob) throw StateError('Photo introuvable');
    return MemoryImage(data.bytes);
  }

  Future<String> _uploadToFirestore({
    required String driverId,
    required String incidentId,
    required File file,
  }) async {
    final jpeg = await compute(
      DriverDocumentStorage.compressForFirestore,
      await file.readAsBytes(),
    );
    final ref = _firestore.collection('incident_photos').doc(incidentId);
    await ref.set({
      'driver_id': driverId,
      'incident_id': incidentId,
      'content_type': 'image/jpeg',
      'size': jpeg.length,
      'data': Blob(jpeg),
      'created_at': FieldValue.serverTimestamp(),
    });
    return '$_firestorePrefix${ref.path}';
  }

  static Future<String> _uploadToStorage({
    required String driverId,
    required String incidentId,
    required File file,
  }) async {
    final ref = FirebaseStorage.instance.ref(
      'incidents/$driverId/$incidentId.jpg',
    );
    await ref.putFile(file, SettableMetadata(contentType: 'image/jpeg'));
    return ref.getDownloadURL();
  }
}
