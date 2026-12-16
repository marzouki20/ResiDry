import 'package:flutter_test/flutter_test.dart';
import 'package:ttttttteee/features/residents/presentation/pages/residence_form_validation.dart';

void main() {
  test('residence text validators trim and enforce boundaries', () {
    expect(validateResidenceName('  Résidence  '), isNull);
    expect(validateResidenceName('ab'), isNotNull);
    expect(validateResidenceName('   '), isNotNull);
    expect(validateResidenceAddress('12 Avenue Test'), isNull);
    expect(validateResidenceAddress('1234'), isNotNull);
    expect(validateResidenceCity('Tunis'), isNull);
    expect(validateResidenceCity('A'), isNotNull);
  });

  test(
    'capacity validator accepts only positive integers and occupancy floor',
    () {
      expect(validateResidenceCapacity('1'), isNull);
      expect(validateResidenceCapacity('0'), isNotNull);
      expect(validateResidenceCapacity('-1'), isNotNull);
      expect(validateResidenceCapacity('1.5'), isNotNull);
      expect(validateResidenceCapacity('4', occupants: 5), isNotNull);
      expect(validateResidenceCapacity('5', occupants: 5), isNull);
    },
  );
}
