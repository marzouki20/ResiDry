import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../../database/firebase_connection.dart';
import '../domain/driver_contract.dart';

/// A driver's contract and whether it was signed.
class ContractState {
  const ContractState({
    required this.contract,
    required this.status,
    this.signedAt,
    this.signerName,
    this.fingerprint,
    this.signature,
  });

  final DriverContract contract;
  final ContractStatus status;
  final DateTime? signedAt;
  final String? signerName;
  final String? fingerprint;

  /// The drawn signature (JPEG), once signed.
  final Uint8List? signature;

  bool get signed => status == ContractStatus.signed;
}

/// Reads and signs the driver's contract in Firestore.
///
/// The signed text, its SHA-256 fingerprint, the date and the drawn
/// signature are kept in `drivers/{uid}.contract` and
/// `drivers/{uid}/documents/contract_signature`.
class DriverContractRepository {
  DriverContractRepository({this.firestore, this.driverUid});

  /// For tests; the app uses the default Firebase instance.
  final FirebaseFirestore? firestore;
  final String? driverUid;

  bool get available => firestore != null || Firebase.apps.isNotEmpty;

  FirebaseFirestore get _db => firestore ?? FirebaseConnection.firestore;

  String? get uid => driverUid ?? FirebaseConnection.auth.currentUser?.uid;

  DocumentReference<Map<String, dynamic>> _driver(String uid) =>
      _db.collection('drivers').doc(uid);

  DocumentReference<Map<String, dynamic>> _signatureDoc(String uid) =>
      _driver(uid).collection('documents').doc('contract_signature');

  /// The contract of the signed-in driver, or null without Firebase or
  /// without a driver profile.
  Future<ContractState?> load({DateTime? now}) async {
    if (!available) return null;
    final id = uid;
    if (id == null) return null;
    final snap = await _driver(id).get();
    final data = snap.data();
    if (data == null) return null;

    String? phone;
    try {
      phone =
          (await _db.collection('users').doc(id).get()).data()?['phone']
              as String?;
    } on FirebaseException {
      phone = null;
    }

    final status = ContractStatus.fromDriverDoc(data);
    final raw = data['contract'] is Map
        ? Map<String, dynamic>.from(data['contract'] as Map)
        : const <String, dynamic>{};
    Uint8List? signature;
    if (status == ContractStatus.signed) {
      try {
        final sig = (await _signatureDoc(id).get()).data()?['data'];
        if (sig is Blob) signature = sig.bytes;
      } on FirebaseException catch (error) {
        debugPrint('Contract signature not loaded: ${error.code}');
      }
    }
    return ContractState(
      contract: DriverContract.fromDriverDoc(
        id,
        data,
        phone: phone,
        now: now ?? DateTime.now(),
      ),
      status: status,
      signedAt: raw['signed_at'] is Timestamp
          ? (raw['signed_at'] as Timestamp).toDate()
          : null,
      signerName: raw['signer_name'] as String?,
      fingerprint: raw['fingerprint'] as String?,
      signature: signature,
    );
  }

  /// Saves the signature, then marks the contract as signed with the exact
  /// text the driver read.
  Future<void> sign({
    required DriverContract contract,
    required Uint8List signatureJpeg,
  }) async {
    final id = uid;
    if (id == null) {
      throw StateError(
        'Aucun livreur connecté : le contrat ne peut pas être signé.',
      );
    }
    await _signatureDoc(id).set({
      'kind': 'contract_signature',
      'content_type': 'image/jpeg',
      'size': signatureJpeg.length,
      'data': Blob(signatureJpeg),
      'uploaded_at': FieldValue.serverTimestamp(),
    });
    await _driver(id).update({
      'contract': {
        'status': 'signed',
        'version': DriverContract.version,
        'number': contract.number,
        'issued_at': contract.issuedAt.toIso8601String(),
        'signed_at': FieldValue.serverTimestamp(),
        'signer_name': contract.fullName,
        'text': contract.text,
        'fingerprint': contract.fingerprint,
        'signature_ref': _signatureDoc(id).path,
        'method': 'in_app_drawn_signature',
      },
      'updated_at': FieldValue.serverTimestamp(),
    });
  }
}
