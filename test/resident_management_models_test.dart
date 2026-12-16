import 'package:flutter_test/flutter_test.dart';
import 'package:ttttttteee/features/residents/data/resident_management_models.dart';

void main() {
  test('residence mapping preserves capacity and coordinates', () {
    final residence = ManagedResidence.fromMap('res-1', {
      'name': 'Test Residence',
      'address': '1 Test Street',
      'city': 'Tunis',
      'capacity': 120,
      'latitude': 36.8065,
      'longitude': 10.1815,
    });

    expect(residence.capacity, 120);
    expect(residence.latitude, 36.8065);
    expect(residence.toMap()['longitude'], 10.1815);
  });

  test('legacy residence keeps its missing status and capacity shape', () {
    final residence = ManagedResidence.fromMap('legacy-1', {
      'name': 'Legacy Residence',
      'address': 'Old Street',
      'city': 'Tunis',
      'latitude': 36.8,
      'longitude': 10.1,
      'radius': 300,
      'legacyCode': 'preserved-in-firestore',
    });

    expect(residence.capacity, 0);
    expect(residence.status, isNull);
    expect(residence.toMap().containsKey('status'), isFalse);
  });

  test('inactive residence status is preserved when mapped for saving', () {
    final residence = ManagedResidence.fromMap('inactive-1', {
      'name': 'Closed Residence',
      'address': 'Old Street',
      'city': 'Tunis',
      'capacity': 20,
      'latitude': 36.8,
      'longitude': 10.1,
      'radius': 300,
      'status': 'inactive',
    });

    expect(residence.toMap()['status'], 'inactive');
  });

  test('apartment occupancy is derived from assigned residents', () {
    final apartment = ManagedApartment.fromMap('apt-1', {
      'residenceId': 'res-1',
      'number': 'A-101',
      'floor': '1',
      'capacity': 2,
      'residentIds': ['uid-1'],
    });

    expect(apartment.occupancy, 1);
    expect(apartment.capacity, 2);
  });
}
