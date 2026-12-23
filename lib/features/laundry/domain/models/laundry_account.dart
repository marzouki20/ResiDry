/// The signed-in Firebase account, read from the team's `users/{uid}` document.
class LaundryAccount {
  const LaundryAccount({
    required this.id,
    required this.name,
    required this.role,
    this.email = '',
  });

  /// Firebase Authentication uid.
  final String id;
  final String name, role, email;
}

/// How a resident wants to be told about their laundry.
class LaundryPreferences {
  const LaundryPreferences({
    this.email = true,
    this.sms = false,
    this.phone = '',
  });
  final bool email, sms;
  final String phone;

  static bool validPhone(String value) =>
      RegExp(r'^\+216[234579]\d{7}$').hasMatch(value);
}
