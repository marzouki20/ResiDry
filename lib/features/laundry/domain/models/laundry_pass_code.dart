/// The text inside a laundry pass QR code. The code itself is secret: only the
/// resident can read it, so a scan proves that the resident was present.
class LaundryPassCode {
  const LaundryPassCode(this.laundryId, this.code);
  final String laundryId, code;

  static const _prefix = 'RESIDRY-LAUNDRY';
  String get text => '$_prefix|$laundryId|$code';

  static LaundryPassCode? parse(String? text) {
    final parts = text?.split('|') ?? const [];
    return parts.length == 3 &&
            parts[0] == _prefix &&
            parts[1].isNotEmpty &&
            !parts[1].contains('/') &&
            RegExp(r'^[A-Z2-9]{20}$').hasMatch(parts[2])
        ? LaundryPassCode(parts[1], parts[2])
        : null;
  }
}
