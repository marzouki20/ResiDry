import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../database/firebase_connection.dart';
import '../domain/driver_contract.dart';
import '../domain/driver_documents.dart';
import '../domain/driver_onboarding_draft.dart';
import '../domain/driver_verification.dart';
import '../domain/registration_precheck.dart';

/// Reads and writes the driver's onboarding data.
///
/// - While the driver is filling the steps, the draft is kept on the phone
///   (SharedPreferences) so a closed app resumes at the same step.
/// - At the end, the profile is written once to Firestore `drivers/{uid}`
///   and the local draft is removed.
class DriverOnboardingRepository {
  const DriverOnboardingRepository();

  static const _draftKeyPrefix = 'driver_onboarding_draft_';

  bool get _firebaseReady => Firebase.apps.isNotEmpty;

  String? get currentUid =>
      _firebaseReady ? FirebaseConnection.auth.currentUser?.uid : null;

  String _draftKey(String? uid) => '$_draftKeyPrefix${uid ?? 'local'}';

  /// Where this driver's application stands.
  Future<DriverVerification> loadVerification() async {
    final uid = currentUid;
    if (uid == null) return DriverVerification.none;
    try {
      final doc = await FirebaseConnection.firestore
          .collection('drivers')
          .doc(uid)
          .get();
      return DriverVerification.fromDriverDoc(doc.data());
    } on FirebaseException {
      return DriverVerification.none;
    }
  }

  /// Live updates of the application, so the waiting screen moves on as
  /// soon as an administrator decides.
  Stream<DriverVerification> watchVerification() {
    final uid = currentUid;
    if (uid == null) return Stream.value(DriverVerification.none);
    return FirebaseConnection.firestore
        .collection('drivers')
        .doc(uid)
        .snapshots()
        .map((doc) => DriverVerification.fromDriverDoc(doc.data()));
  }

  Future<DriverOnboardingDraft> loadDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_draftKey(currentUid));
    if (raw == null) return const DriverOnboardingDraft();
    try {
      return DriverOnboardingDraft.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const DriverOnboardingDraft();
    }
  }

  Future<void> saveDraft(DriverOnboardingDraft draft) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_draftKey(currentUid), jsonEncode(draft.toJson()));
  }

  Future<void> clearDraft() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_draftKey(currentUid));
  }

  /// Sends the finished application to `drivers/{uid}` for review. The
  /// driver stays unavailable until an administrator approves it.
  Future<void> submitForVerification({
    required DriverOnboardingDraft draft,
    required ComplianceReport compliance,
    required String fullName,
    required double latitude,
    required double longitude,
    RegistrationPrecheck? aiPrecheck,
  }) async {
    if (!_firebaseReady) {
      // Firebase not configured (tests, demo): keep the flow usable.
      await clearDraft();
      return;
    }
    final uid = currentUid;
    if (uid == null) {
      // Never pretend the application was sent when nobody is signed in.
      throw StateError('No Firebase user: the application cannot be sent.');
    }
    final user = FirebaseConnection.auth.currentUser;
    final ref = FirebaseConnection.firestore.collection('drivers').doc(uid);
    final existing = await ref.get();
    final details = draft.details;
    await ref.set({
      'user_id': uid,
      'full_name': fullName,
      'email': user?.email,
      'vehicle_type': draft.vehicle!.id,
      'capacity_kg': draft.capacityKg,
      'service_zone': draft.zone!.toMap(),
      'status': 'pending_verification',
      'available': false,
      'last_latitude': latitude,
      'last_longitude': longitude,
      'last_seen_at': FieldValue.serverTimestamp(),
      'deliveries_completed': existing.data()?['deliveries_completed'] ?? 0,
      'onboarding_completed': true,
      'vehicle_details': {
        ...details.toJson(),
        if (details.plate != null)
          'plate': VehicleCompliance.normalizePlate(details.plate!),
      },
      'documents': {
        for (final (kind, side) in draft.requiredPhotos)
          if (draft.photo(kind, side)?.storagePath case final path?)
            documentKey(kind, side): {
              'kind': kind.id,
              'side': side.id,
              'storage_path': path,
            },
      },
      // AI reading of the carte grise, only when done on the values sent.
      // Advice for the administrator, never a decision.
      'ai_precheck': aiPrecheck?.toJson(),
      'compliance': {
        'payload_kg': compliance.payloadKg,
        'max_capacity_kg': compliance.maxCapacityKg,
        'warnings': [
          for (final issue in compliance.issues)
            if (!issue.blocking) issue.message,
        ],
      },
      'verification': {
        'status': VerificationStatus.pending.id,
        'submitted_at': FieldValue.serverTimestamp(),
        'rejections': <String, String>{},
        'note': null,
        'submission': draft.copyWith(step: 0).toJson(),
      },
      if (!existing.exists) 'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await clearDraft();
  }

  /// Rebuilds the onboarding of a rejected driver from what they sent,
  /// with the refused photos removed so they must be taken again.
  DriverOnboardingDraft draftForResubmission(DriverVerification verification) {
    final submitted = verification.submission == null
        ? const DriverOnboardingDraft()
        : DriverOnboardingDraft.fromJson(verification.submission!);
    final photos = {
      for (final entry in submitted.photos.entries)
        if (!verification.rejections.containsKey(entry.key))
          entry.key: entry.value,
    };
    return submitted.copyWith(step: 1, photos: photos);
  }
}

/// Administrator side of driver verification.
class DriverVerificationReviewRepository {
  const DriverVerificationReviewRepository();

  CollectionReference<Map<String, dynamic>> get _drivers =>
      FirebaseConnection.firestore.collection('drivers');

  /// Applications waiting for a decision, oldest first.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> pending() {
    return _drivers
        .where('verification.status', isEqualTo: VerificationStatus.pending.id)
        .snapshots()
        .map((snapshot) {
          final docs = snapshot.docs.toList()
            ..sort((a, b) {
              Timestamp? at(QueryDocumentSnapshot<Map<String, dynamic>> d) =>
                  (d.data()['verification'] as Map?)?['submitted_at']
                      as Timestamp?;
              final ta = at(a), tb = at(b);
              if (ta == null || tb == null) return 0;
              return ta.compareTo(tb);
            });
          return docs;
        });
  }

  Future<void> approve(String uid) {
    return _drivers.doc(uid).update({
      'status': 'active',
      'available': true,
      'verification.status': VerificationStatus.approved.id,
      'verification.rejections': <String, String>{},
      'verification.reviewed_at': FieldValue.serverTimestamp(),
      'verification.reviewed_by': FirebaseConnection.auth.currentUser?.uid,
      // The contract to sign, filled in from the approved application.
      'contract': {
        'status': 'to_sign',
        'version': DriverContract.version,
        'number': DriverContract.numberFor(uid, DateTime.now()),
        'issued_at': DateTime.now().toIso8601String(),
      },
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  /// [rejections] maps a document key (or [DriverVerification.detailsKey])
  /// to the reason shown to the driver.
  Future<void> reject(
    String uid, {
    required Map<String, String> rejections,
    String? note,
  }) {
    return _drivers.doc(uid).update({
      'status': 'rejected',
      'available': false,
      'verification.status': VerificationStatus.rejected.id,
      'verification.rejections': rejections,
      'verification.note': note,
      'verification.reviewed_at': FieldValue.serverTimestamp(),
      'verification.reviewed_by': FirebaseConnection.auth.currentUser?.uid,
      'updated_at': FieldValue.serverTimestamp(),
    });
  }
}
