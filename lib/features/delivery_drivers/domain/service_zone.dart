import 'dart:math' as math;

/// The area a driver accepts missions in: a centre point and a radius,
/// like the location filter of a marketplace app.
///
/// Stored in Firestore as the `service_zone` map of `drivers/{uid}`.
class ServiceZone {
  const ServiceZone({
    required this.label,
    required this.latitude,
    required this.longitude,
    required this.radiusKm,
    this.governorate,
    this.delegation,
  });

  /// Default centre used before the driver picks anything (Tunis).
  static const fallback = ServiceZone(
    label: 'Tunis',
    latitude: 36.8065,
    longitude: 10.1815,
    radiusKm: 10,
    governorate: 'Tunis',
  );

  final String label;
  final double latitude;
  final double longitude;
  final double radiusKm;

  /// Gouvernorat, e.g. « Tunis », from reverse geocoding.
  final String? governorate;

  /// Délégation, e.g. « La Marsa », from reverse geocoding.
  final String? delegation;

  ServiceZone copyWith({
    String? label,
    double? latitude,
    double? longitude,
    double? radiusKm,
    String? governorate,
    String? delegation,
    bool clearArea = false,
  }) {
    return ServiceZone(
      label: label ?? this.label,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      radiusKm: radiusKm ?? this.radiusKm,
      governorate: clearArea ? governorate : governorate ?? this.governorate,
      delegation: clearArea ? delegation : delegation ?? this.delegation,
    );
  }

  /// True when the point is inside the zone. Used later to match missions.
  bool contains(double lat, double lng) =>
      distanceKm(latitude, longitude, lat, lng) <= radiusKm;

  /// Surface covered, in km².
  double get areaKm2 => math.pi * radiusKm * radiusKm;

  String get radiusLabel => radiusKm < 1
      ? '${(radiusKm * 1000).round()} m'
      : '${radiusKm.toStringAsFixed(radiusKm % 1 == 0 ? 0 : 1)} km';

  Map<String, dynamic> toMap() => {
    'label': label,
    'latitude': latitude,
    'longitude': longitude,
    'radius_km': radiusKm,
    'governorate': governorate,
    'delegation': delegation,
  };

  static ServiceZone? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final lat = raw['latitude'];
    final lng = raw['longitude'];
    final radius = raw['radius_km'];
    if (lat is! num || lng is! num || radius is! num) return null;
    return ServiceZone(
      label: raw['label'] as String? ?? '',
      latitude: lat.toDouble(),
      longitude: lng.toDouble(),
      radiusKm: radius.toDouble(),
      governorate: raw['governorate'] as String?,
      delegation: raw['delegation'] as String?,
    );
  }

  /// Great-circle distance (haversine) in kilometres.
  static double distanceKm(double lat1, double lng1, double lat2, double lng2) {
    const earthRadiusKm = 6371.0;
    double rad(double deg) => deg * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLng = rad(lng2 - lng1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rad(lat1)) *
            math.cos(rad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return earthRadiusKm * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  @override
  bool operator ==(Object other) =>
      other is ServiceZone &&
      other.label == label &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.radiusKm == radiusKm &&
      other.governorate == governorate &&
      other.delegation == delegation;

  @override
  int get hashCode => Object.hash(
    label,
    latitude,
    longitude,
    radiusKm,
    governorate,
    delegation,
  );
}
