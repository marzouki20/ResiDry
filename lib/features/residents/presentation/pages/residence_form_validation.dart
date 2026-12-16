const int maxResidenceCapacity = 9223372036854775807;

String? validateResidenceName(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return 'Name is required.';
  if (text.length < 3 || text.length > 100) {
    return 'Name must contain 3 to 100 characters.';
  }
  return null;
}

String? validateResidenceAddress(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return 'Address is required.';
  if (text.length < 5 || text.length > 200) {
    return 'Address must contain 5 to 200 characters.';
  }
  return null;
}

String? validateResidenceCity(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return 'City is required.';
  if (text.length < 2 || text.length > 100) {
    return 'City must contain 2 to 100 characters.';
  }
  return null;
}

String? validateResidenceCapacity(String? value, {int occupants = 0}) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return 'Capacity is required.';
  if (!RegExp(r'^\d+$').hasMatch(text)) {
    return 'Capacity must be a whole number.';
  }
  final capacity = int.tryParse(text);
  if (capacity == null || capacity < 1 || capacity > maxResidenceCapacity) {
    return 'Capacity must be between 1 and $maxResidenceCapacity.';
  }
  if (capacity < occupants) {
    return 'Capacity cannot be lower than current occupancy ($occupants).';
  }
  return null;
}
