import 'dart:convert';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../../database/firebase_connection.dart';
import '../../domain/models/laundry_account.dart';
import '../../domain/models/laundry_complaint.dart';
import '../../domain/models/laundry_item.dart';
import '../../domain/models/laundry_pass_code.dart';
import '../../domain/models/laundry_quote.dart';
import '../../domain/models/laundry_rating.dart';
import '../../domain/models/laundry_role.dart';
import '../../domain/models/laundry_sorting.dart';
import '../../domain/models/laundry_status_change.dart';
import '../../domain/models/laundry_workload.dart';
import '../../domain/services/complaint_service.dart';
import '../../domain/services/laundry_statistics_service.dart';
import '../../domain/services/loyalty_service.dart';
import '../../domain/services/planning_service.dart';
import '../../domain/services/pricing_service.dart';
import '../../domain/services/sorting_service.dart';
import '../models/laundry_complaint_data.dart';
import '../models/laundry_details.dart';
import '../models/laundry_report.dart';
import '../models/laundry_sorting_data.dart';
import '../services/complaint_photo_service.dart';
import '../services/laundry_api.dart';

part 'laundry_request_operations.dart';
part 'laundry_sorting_operations.dart';
part 'laundry_complaint_operations.dart';
part 'laundry_loyalty_operations.dart';

typedef _Row = Map<String, dynamic>;

class LaundryException implements Exception {
  const LaundryException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Firestore access for the Laundry feature.
///
/// Every operation checks the role stored in `users/{uid}` to give a clear
/// message; `firestore.rules` enforces the same permissions on the server.
class LaundryRepository {
  LaundryRepository({
    FirebaseFirestore? firestore,
    String? Function()? uid,
    DateTime Function()? clock,
    LaundryApi? api,
  }) : _db = firestore ?? FirebaseConnection.firestore,
       _uid = uid ?? (() => FirebaseAuth.instance.currentUser?.uid),
       _clock = clock ?? DateTime.now,
       api = api ?? LaundryApi();

  final FirebaseFirestore _db;
  final String? Function() _uid;
  final DateTime Function() _clock;
  final LaundryApi api;
  LaundryAccount? _cached;

  static const _allRoles = {...LaundryRole.values};

  CollectionReference<_Row> get _items => _db.collection('laundry_items');
  CollectionReference<_Row> get _events => _db.collection('laundry_events');
  CollectionReference<_Row> get _pricing => _db.collection('laundry_pricing');
  CollectionReference<_Row> get _payments => _db.collection('laundry_payments');
  CollectionReference<_Row> get _serviceDocs =>
      _db.collection('laundry_services');
  CollectionReference<_Row> get _tariffDocs =>
      _db.collection('laundry_tariffs');
  CollectionReference<_Row> get _profiles => _db.collection('laundry_profiles');
  CollectionReference<_Row> get _complaints =>
      _db.collection('laundry_complaints');
  CollectionReference<_Row> get _passes => _db.collection('laundry_passes');
  CollectionReference<_Row> get _ratings => _db.collection('laundry_ratings');
  CollectionReference<_Row> get _photos =>
      _db.collection('laundry_complaint_photos');

  Future<LaundryAccount> _account() async {
    final uid = _uid();
    if (uid == null) {
      throw const LaundryException('Connectez-vous pour accéder au linge.');
    }
    final cached = _cached;
    if (cached != null && cached.id == uid) return cached;
    final data = (await _db.collection('users').doc(uid).get()).data();
    if (data == null) {
      throw const LaundryException(
        'Votre compte ne permet pas cette opération.',
      );
    }
    return _cached = LaundryAccount(
      id: uid,
      name: data['username'] as String? ?? '',
      email: data['email'] as String? ?? '',
      role: data['role'] as String? ?? '',
    );
  }

  Future<T> _authorized<T>(
    Set<LaundryRole> roles,
    Future<T> Function(LaundryAccount actor, LaundryRole role) action,
  ) async {
    final actor = await _account();
    final role = laundryRoleFromUserRole(actor.role);
    if (role == null || !roles.contains(role)) {
      throw const LaundryException(
        'Votre compte ne permet pas cette opération.',
      );
    }
    try {
      return await action(actor, role);
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        throw const LaundryException('Opération non autorisée.');
      }
      rethrow;
    }
  }

  Future<LaundryAccount> getCurrentUser() =>
      _authorized(_allRoles, (actor, role) async => actor);

  /// Residents cannot be listed from the team's private `users` collection.
  /// Each account therefore publishes its own name here when it opens Laundry.
  Future<void> publishProfile(String language) =>
      _authorized(_allRoles, (actor, role) async {
        final ref = _profiles.doc(actor.id);
        final saved = (await ref.get()).data();
        if (saved != null &&
            saved['name'] == actor.name &&
            saved['role'] == actor.role &&
            saved['language'] == language) {
          return;
        }
        await ref.set({
          'name': actor.name,
          'role': actor.role,
          'language': language,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

  Future<List<LaundryAccount>> getResidents() =>
      _authorized({LaundryRole.admin}, (actor, role) async {
        final rows = await _profiles
            .where(
              'role',
              isEqualTo: userRoleFromLaundryRole(LaundryRole.resident),
            )
            .get();
        return rows.docs
            .map(
              (row) => LaundryAccount(
                id: row.id,
                name: row.data()['name'] as String? ?? '',
                role: row.data()['role'] as String,
              ),
            )
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));
      });

  Future<LaundryPreferences> getPreferences() =>
      _authorized({LaundryRole.resident}, (actor, role) async {
        final data = (await _profiles.doc(actor.id).get()).data() ?? const {};
        return LaundryPreferences(
          email: data['email_notifications'] as bool? ?? true,
          sms: data['sms_notifications'] as bool? ?? false,
          phone: data['phone'] as String? ?? '',
        );
      });

  Future<void> savePreferences(LaundryPreferences value) =>
      _authorized({LaundryRole.resident}, (actor, role) async {
        if (value.phone.isEmpty
            ? value.sms
            : !LaundryPreferences.validPhone(value.phone)) {
          throw const LaundryException(
            'Saisissez un numéro tunisien valide (+216XXXXXXXX).',
          );
        }
        await _profiles.doc(actor.id).set({
          'name': actor.name,
          'role': actor.role,
          'email_notifications': value.email,
          'sms_notifications': value.sms,
          'phone': value.phone,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

  /// The only requests this role may query; the security rules require the
  /// same filters.
  Query<_Row> _visibleItems(LaundryAccount actor, LaundryRole role) =>
      switch (role) {
        LaundryRole.resident => _items.where(
          'resident_id',
          isEqualTo: actor.id,
        ),
        LaundryRole.driver => _items.where(
          'status',
          whereIn: ['ready', 'delivered'],
        ),
        _ => _items,
      };

  /// Emits whenever a visible request changes on any device.
  Stream<void> watchChanges() async* {
    final actor = await _account();
    final role = laundryRoleFromUserRole(actor.role);
    if (role == null) return;
    yield* _visibleItems(actor, role).snapshots().skip(1).map((_) {});
  }

  /// Best effort: an email problem must never undo a saved laundry change.
  void _notify(String eventId) {
    if (api.enabled) api.notify(eventId).ignore();
  }

  void _addEvent(
    Transaction tx, {
    required String type,
    required String sourceId,
    required String laundryId,
    required String residentId,
    required String? oldStatus,
    required String newStatus,
    required LaundryAccount actor,
    required int revision,
    String note = '',
  }) => tx.set(_events.doc('${sourceId}_$revision'), {
    'event_type': type,
    'laundry_id': laundryId,
    if (type == 'complaint_status') 'complaint_id': sourceId,
    'resident_id': residentId,
    'old_status': oldStatus,
    'new_status': newStatus,
    'actor_id': actor.id,
    'actor_name': actor.name,
    'note': note,
    'revision': revision,
    'created_at': FieldValue.serverTimestamp(),
  });

  DateTime _date(Object? value) =>
      value is Timestamp ? value.toDate().toUtc() : _clock().toUtc();
}
