import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../domain/models/societe_lavage.dart';

class CompanyInvitationResult {
  const CompanyInvitationResult({
    required this.success,
    this.societeId,
    this.message,
  });

  final bool success;
  final String? societeId;
  final String? message;
}

class CompanyInvitationService {
  CompanyInvitationService._();
  static final CompanyInvitationService instance = CompanyInvitationService._();

  static const String _secondaryAppName = 'companyCreator';

  String _generateTempPassword() {
    const chars =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#';
    final random = Random.secure();
    return List<int>.generate(14, (_) => random.nextInt(chars.length))
        .map((index) => chars[index])
        .join();
  }

  Future<FirebaseApp> _getSecondaryApp() async {
    try {
      return Firebase.app(_secondaryAppName);
    } catch (_) {
      return Firebase.initializeApp(
        name: _secondaryAppName,
        options: Firebase.app().options,
      );
    }
  }

  Future<CompanyInvitationResult> createCompanyAndInvite({
    required SocieteLavage societe,
  }) async {
    final email = societe.email.trim();
    if (email.isEmpty) {
      return const CompanyInvitationResult(
        success: false,
        message: 'Veuillez saisir un email pour la société.',
      );
    }

    final firestore = FirebaseFirestore.instance;
    final societeDocRef = firestore.collection('societes').doc();
    final societeId = societeDocRef.id;

    try {
      final secondaryApp = await _getSecondaryApp();
      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);

      final credential = await secondaryAuth.createUserWithEmailAndPassword(
        email: email,
        password: _generateTempPassword(),
      );
      final newUid = credential.user?.uid;
      if (newUid == null) {
        return const CompanyInvitationResult(
          success: false,
          message: 'Impossible de créer le compte utilisateur.',
        );
      }

      await credential.user?.updateDisplayName(societe.nom.trim());

      final secondaryFirestore = FirebaseFirestore.instanceFor(app: secondaryApp);
      await secondaryFirestore.collection('users').doc(newUid).set({
        'email': email,
        'name': societe.nom.trim(),
        'role': 'Société de lavage',
        'societeId': societeId,
        'mustChangePassword': true,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await societeDocRef.set({
        'id': societeId,
        'nom': societe.nom.trim(),
        'adresse': societe.adresse.trim(),
        'telephone': societe.telephone.trim(),
        'email': email,
        'capaciteMaxKg': societe.capaciteMaxKg,
        'description': societe.description.trim(),
        'statut': societe.statut,
        'ownerUid': newUid,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await secondaryAuth.signOut();

      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);

      return CompanyInvitationResult(
        success: true,
        societeId: societeId,
        message:
            'Société enregistrée dans Firestore et email envoyé à $email !',
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        await societeDocRef.set({
          'id': societeId,
          'nom': societe.nom.trim(),
          'adresse': societe.adresse.trim(),
          'telephone': societe.telephone.trim(),
          'email': email,
          'capaciteMaxKg': societe.capaciteMaxKg,
          'description': societe.description.trim(),
          'statut': societe.statut,
          'createdAt': FieldValue.serverTimestamp(),
        });
        return CompanyInvitationResult(
          success: true,
          societeId: societeId,
          message:
              'Société enregistrée dans Firestore (compte email déjà existant).',
        );
      }
      return CompanyInvitationResult(
        success: false,
        message: e.message ?? 'Erreur Firebase Auth (${e.code}).',
      );
    } catch (e) {
      return CompanyInvitationResult(
        success: false,
        message: 'Erreur Firestore : $e',
      );
    }
  }
}
