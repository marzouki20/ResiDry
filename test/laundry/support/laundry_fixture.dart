import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:ttttttteee/features/laundry/data/models/laundry_details.dart';
import 'package:ttttttteee/features/laundry/data/repositories/laundry_repository.dart';
import 'package:ttttttteee/features/laundry/data/services/laundry_api.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_item.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_quote.dart';

/// An in-memory Firestore with one account of each role.
class LaundryFixture {
  LaundryFixture._(this.db);
  final FakeFirebaseFirestore db;

  static Future<LaundryFixture> create() async {
    final fixture = LaundryFixture._(FakeFirebaseFirestore());
    for (final (id, name, role) in [
      ('lina', 'Lina', 'Résident'),
      ('omar', 'Omar', 'Résident'),
      ('admin', 'Amira', 'Administrateur'),
      ('company', 'Clean Co', 'Société de lavage'),
      ('driver', 'Sami', 'Livreur'),
    ]) {
      await fixture.db.collection('users').doc(id).set({
        'username': name,
        'email': '$id@example.com',
        'role': role,
      });
    }
    // Residents become selectable once they have opened Laundry.
    await fixture.as('lina').publishProfile('en');
    return fixture;
  }

  LaundryRepository as(String? uid, {LaundryApi? api}) => LaundryRepository(
    firestore: db,
    uid: () => uid,
    api: api ?? LaundryApi(baseUrl: ''),
  );

  Future<Map<String, dynamic>?> read(String path) async =>
      (await db.doc(path).get()).data();

  static LaundryDetails draft({
    String id = 'R1',
    String? resident = 'lina',
    int quantity = 2,
    int? weight = 1500,
    int revision = 0,
    LaundryStatus status = LaundryStatus.deposited,
  }) => LaundryDetails(
    item: LaundryItem(
      id: id,
      residentId: resident,
      residentName: '',
      serviceType: '',
      status: status,
      price: 0,
    ),
    lines: [
      LaundryLine(
        id: 'L1',
        garment: 'Shirts',
        serviceId: 'washing',
        quantity: quantity,
        weightGrams: weight,
      ),
    ],
    revision: revision,
  );

  Future<void> tariff({int price = 4000}) => as('admin').saveTariff(
    serviceId: 'washing',
    basis: LaundryPricingBasis.perKilogram,
    unitPriceMillimes: price,
    estimatedMinutes: 60,
  );

  Future<void> move(LaundryStatus from, LaundryStatus to) =>
      as(to == LaundryStatus.delivered ? 'driver' : 'company')
          .transitionStatus('R1', expectedStatus: from, newStatus: to);

  /// What the Laundry API writes when a payment begins or succeeds.
  Future<void> payment(String state) => db.doc('laundry_payments/R1').set({
    'resident_id': 'lina',
    'state': state,
    'at': Timestamp.now(),
  });
}
