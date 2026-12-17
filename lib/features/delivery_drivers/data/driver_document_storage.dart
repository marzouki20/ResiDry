import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;

import '../../../database/firebase_connection.dart';
import '../domain/driver_documents.dart';

/// Where document photos are kept.
enum DocumentBackend {
  /// Compressed JPEG in `drivers/{uid}/documents/{key}`. Works on the free
  /// Spark plan.
  firestore,

  /// Full-quality file in Firebase Storage `driver_documents/{uid}/`.
  /// Needs Storage enabled (Blaze plan) and `storage.rules` deployed.
  storage,
}

/// Saves driver document photos and gives them back for review.
///
/// Only the driver can write their photos and only administrators can
/// read them (Firestore rules for `drivers/{uid}/documents`, and
/// `storage.rules` for the Storage backend).
class DriverDocumentStorage {
  const DriverDocumentStorage({this.backend = defaultBackend});

  /// Switch to [DocumentBackend.storage] once Firebase Storage is enabled.
  static const defaultBackend = DocumentBackend.firestore;

  static const storageFolder = 'driver_documents';
  static const _firestorePrefix = 'firestore:';

  /// A Firestore document holds at most 1 MiB; keep a safe margin.
  static const maxFirestoreBytes = 900 * 1024;

  final DocumentBackend backend;

  /// False in tests and demos without Firebase or a signed-in user: photos
  /// then stay on the phone.
  bool get available =>
      Firebase.apps.isNotEmpty && FirebaseConnection.auth.currentUser != null;

  /// Saves [localPath] and returns the reference stored in the driver's
  /// profile (`DocumentPhoto.storagePath`).
  Future<String> upload({
    required DocumentKind kind,
    required DocumentSide side,
    required String localPath,
  }) async {
    final uid = FirebaseConnection.auth.currentUser!.uid;
    final key = documentKey(kind, side);
    return switch (backend) {
      DocumentBackend.firestore => _uploadToFirestore(
        uid,
        key,
        kind,
        side,
        localPath,
      ),
      DocumentBackend.storage => _uploadToStorage(
        uid,
        key,
        kind,
        side,
        localPath,
      ),
    };
  }

  /// The JPEG bytes behind a reference returned by [upload].
  Future<Uint8List> bytes(String reference) async {
    if (reference.startsWith(_firestorePrefix)) {
      final doc = await FirebaseConnection.firestore
          .doc(reference.substring(_firestorePrefix.length))
          .get();
      final data = doc.data()?['data'];
      if (data is! Blob) throw StateError('Photo introuvable');
      return data.bytes;
    }
    final data = await FirebaseStorage.instance
        .ref(reference)
        .getData(DriverDocumentStorage.maxFirestoreBytes * 12);
    if (data == null) throw StateError('Photo introuvable');
    return data;
  }

  /// The photo behind a reference returned by [upload].
  Future<ImageProvider> image(String reference) async {
    if (reference.startsWith(_firestorePrefix)) {
      final doc = await FirebaseConnection.firestore
          .doc(reference.substring(_firestorePrefix.length))
          .get();
      final data = doc.data()?['data'];
      if (data is! Blob) throw StateError('Photo introuvable');
      return MemoryImage(data.bytes);
    }
    final url = await FirebaseStorage.instance.ref(reference).getDownloadURL();
    return NetworkImage(url);
  }

  Future<String> _uploadToFirestore(
    String uid,
    String key,
    DocumentKind kind,
    DocumentSide side,
    String localPath,
  ) async {
    final original = await File(localPath).readAsBytes();
    final jpeg = await compute(compressForFirestore, original);
    final ref = FirebaseConnection.firestore
        .collection('drivers')
        .doc(uid)
        .collection('documents')
        .doc(key);
    await ref.set({
      'kind': kind.id,
      'side': side.id,
      'content_type': 'image/jpeg',
      'size': jpeg.length,
      'data': Blob(jpeg),
      'uploaded_at': FieldValue.serverTimestamp(),
    });
    return '$_firestorePrefix${ref.path}';
  }

  Future<String> _uploadToStorage(
    String uid,
    String key,
    DocumentKind kind,
    DocumentSide side,
    String localPath,
  ) async {
    final extension = _extension(localPath);
    final path = '$storageFolder/$uid/$key.$extension';
    await FirebaseStorage.instance
        .ref(path)
        .putFile(
          File(localPath),
          SettableMetadata(
            contentType: _contentTypes[extension] ?? 'image/jpeg',
            customMetadata: {'kind': kind.id, 'side': side.id},
          ),
        );
    return path;
  }

  /// Resizes and re-encodes a photo as JPEG until it fits in a Firestore
  /// document, keeping it as readable as possible. Runs in an isolate.
  static Uint8List compressForFirestore(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw const FormatException('Image illisible');
    var image = img.bakeOrientation(decoded);
    for (final longSide in const [1800, 1500, 1200, 1000]) {
      if (image.width > longSide || image.height > longSide) {
        image = image.width >= image.height
            ? img.copyResize(image, width: longSide)
            : img.copyResize(image, height: longSide);
      }
      for (final quality in const [82, 72, 62]) {
        final jpeg = img.encodeJpg(image, quality: quality);
        if (jpeg.length <= maxFirestoreBytes) return jpeg;
      }
    }
    throw const FormatException('Image trop lourde');
  }

  static const _contentTypes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'heic': 'image/heic',
  };

  static String _extension(String path) {
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
    return _contentTypes.containsKey(ext) ? ext : 'jpg';
  }

  /// Formats accepted for document photos.
  static bool isSupportedFormat(String path) {
    final dot = path.lastIndexOf('.');
    if (dot < 0) return false;
    return _contentTypes.containsKey(path.substring(dot + 1).toLowerCase());
  }
}
