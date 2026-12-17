import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../database/firebase_connection.dart';
import '../models/residence.dart';

class FirebaseDataStore {
  FirebaseDataStore._();

  static final _firestore = FirebaseConnection.firestore;

  static Future<void> upsertUserProfile({
    required User user,
    required String name,
    required String email,
    required String role,
    String? phone,
  }) {
    return _firestore.collection('users').doc(user.uid).set({
      'username': name.trim(),
      'normalizedUsername': name.trim().toUpperCase(),
      'email': email.trim().toLowerCase(),
      'normalizedEmail': email.trim().toUpperCase(),
      'emailVerified': user.emailVerified,
      'role': role,
      'phone': ?phone,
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
}
