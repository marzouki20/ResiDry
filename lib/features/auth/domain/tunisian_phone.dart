import 'package:flutter/services.dart';

/// Tunisian mobile numbers: `+216` followed by 8 digits.
///
/// Mobile operators use the first digit 2 (Ooredoo), 4 (Lyca / MVNO),
/// 5 (Orange) and 9 (Tunisie Telecom). Fixed lines (3x, 7x) are refused
/// because the driver must be reachable on the road.
class TunisianPhone {
  const TunisianPhone._();

  static const prefix = '+216';
  static const _mobileFirstDigits = {'2', '4', '5', '9'};

  /// Keeps only the 8 national digits, dropping spaces, a `+216`,
  /// `00216` or `216` the user may have typed or pasted.
  static String nationalDigits(String input) {
    var digits = input.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 8) {
      if (digits.startsWith('00216')) {
        digits = digits.substring(5);
      } else if (digits.startsWith('216')) {
        digits = digits.substring(3);
      }
    }
    return digits;
  }

  /// Returns a French error message, or null when the number is valid.
  static String? validate(String input) {
    final digits = nationalDigits(input);
    if (digits.isEmpty) {
      return 'Le numéro de téléphone est obligatoire pour les livreurs.';
    }
    if (digits.length != 8) {
      return 'Le numéro doit contenir 8 chiffres après +216.';
    }
    if (!_mobileFirstDigits.contains(digits[0])) {
      return 'Entrez un numéro mobile tunisien (2x, 4x, 5x ou 9x).';
    }
    return null;
  }

  static bool isValid(String input) => validate(input) == null;

  /// `+21622123456`, the form saved in Firestore.
  static String toE164(String input) => '$prefix${nationalDigits(input)}';

  /// `22 123 456`, the form shown to people.
  static String formatNational(String input) {
    final d = nationalDigits(input);
    final buffer = StringBuffer();
    for (var i = 0; i < d.length; i++) {
      if (i == 2 || i == 5) buffer.write(' ');
      buffer.write(d[i]);
    }
    return buffer.toString();
  }
}

/// Lets the user type at most 8 digits and shows them as `22 123 456`.
class TunisianPhoneInputFormatter extends TextInputFormatter {
  const TunisianPhoneInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = TunisianPhone.nationalDigits(newValue.text);
    if (digits.length > 8) digits = digits.substring(0, 8);
    final text = TunisianPhone.formatNational(digits);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
