import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../database/firebase_connection.dart';
import '../features/residents/mock/residents_mock_data.dart';
import '../models/residence.dart';

class FirebaseDataStore {
  FirebaseDataStore._();

  static final _firestore = FirebaseConnection.firestore;

  static void _logUserFirestoreError(
    String operation,
    String target,
    Object error,
  ) {
    if (error is FirebaseException) {
      debugPrint(
        '[resident-firestore] operation=$operation target=$target '
        'code=${error.code}',
      );
    }
  }

  static Future<void> upsertUserProfile({
    required User user,
    required String name,
    required String email,
    required String role,
  }) {
    return _firestore.collection('users').doc(user.uid).set({
      'username': name.trim(),
      'normalizedUsername': name.trim().toUpperCase(),
      'email': email.trim().toLowerCase(),
      'normalizedEmail': email.trim().toUpperCase(),
      'emailVerified': user.emailVerified,
      'role': role,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<List<Residence>> listResidences() async {
    final snapshot = await _firestore
        .collection('residences')
        .orderBy('name')
        .get();
    return snapshot.docs
        .map(
          (document) =>
              Residence.fromMap({'id': document.id, ...document.data()}),
        )
        .toList();
  }

  static Future<Map<String, dynamic>?> getUserProfile(String uid) async {
    return (await _firestore.collection('users').doc(uid).get()).data();
  }

  static String _normalizedRole(Object? role) =>
      (role as String? ?? '').trim().toLowerCase();

  static Future<bool> hasResidentAdminClaim() async {
    final user = FirebaseConnection.auth.currentUser;
    if (user == null) return false;
    final token = await user.getIdTokenResult();
    final claims = token.claims ?? const <String, dynamic>{};
    return claims['role'] == 'ADMIN' && claims['residentAdmin'] == true;
  }

  static Future<void> _requireAdmin() async {
    final user = FirebaseConnection.auth.currentUser;
    if (user == null) {
      throw StateError('You must be signed in to manage residents.');
    }
    if (!await hasResidentAdminClaim()) {
      throw StateError('Only administrators can manage residents.');
    }
  }

  static Future<List<ResidentProfile>> listResidents() async {
    await _requireAdmin();
    final snapshot = await _firestore.collection('users').get();
    return snapshot.docs
        .where(
          (doc) =>
              _normalizedRole(doc.data()['role']) == 'resident' ||
              _normalizedRole(doc.data()['role']) == 'résident',
        )
        .map((doc) => ResidentProfile.fromFirestore(doc.id, doc.data()))
        .toList()
      ..sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );
  }

  static Future<ResidentProfile?> getCurrentResidentProfile() async {
    final user = FirebaseConnection.auth.currentUser;
    if (user == null) return null;
    try {
      final data = await getUserProfile(user.uid);
      if (data == null) return null;
      return ResidentProfile.fromFirestore(user.uid, data);
    } catch (error) {
      _logUserFirestoreError('USER read profile', 'users/<self>', error);
      rethrow;
    }
  }

  static Future<void> updateResidentProfile(ResidentProfile resident) async {
    final user = FirebaseConnection.auth.currentUser;
    if (user == null || resident.uid != user.uid) {
      throw StateError('You can only edit your own profile.');
    }
    try {
      await _firestore
          .collection('users')
          .doc(user.uid)
          .set(resident.toResidentSelfUpdateMap(), SetOptions(merge: true));
    } catch (error) {
      _logUserFirestoreError('USER update profile', 'users/<self>', error);
      rethrow;
    }
  }

  static Future<void> updateResidentAsAdmin(ResidentProfile resident) async {
    await _requireAdmin();
    final uid = resident.uid;
    if (uid == null || uid.isEmpty) {
      throw StateError('This resident does not have a Firebase profile.');
    }
    await _firestore
        .collection('users')
        .doc(uid)
        .set(resident.toFirestoreMap(), SetOptions(merge: true));
  }

  static Future<void> deleteResidentProfile(String uid) async {
    await _requireAdmin();
    await _firestore.collection('users').doc(uid).delete();
  }
}
