import 'package:flutter_test/flutter_test.dart';
import 'package:ttttttteee/features/residents/mock/residents_mock_data.dart';

void main() {
  test('Firestore profile mapping preserves editable resident fields', () {
    final resident = ResidentProfile.fromFirestore('uid-123', {
      'username': 'Ada Lovelace',
      'email': 'ada@example.com',
      'phone': '+216 20 000 000',
      'residenceName': 'ResiDry Residence',
      'apartmentNumber': 'A-12',
      'role': 'Résident',
    });

    expect(resident.uid, 'uid-123');
    expect(resident.fullName, 'Ada Lovelace');
    expect(resident.email, 'ada@example.com');
    expect(resident.toFirestoreMap()['apartmentNumber'], 'A-12');
    expect(resident.toFirestoreMap()['role'], isNull);
    expect(
      resident.toResidentSelfUpdateMap().keys,
      containsAll(<String>['firstName', 'lastName', 'phone']),
    );
    expect(resident.toResidentSelfUpdateMap().keys, isNot(contains('role')));
  });
}
