import 'driver_onboarding_draft.dart';
import 'service_zone.dart';

/// Practical figures shown with a zone, so the driver picks a radius that
/// matches their vehicle. Speeds are average urban speeds in Tunisia,
/// stops and traffic included; adjust them from real delivery data.
class ZoneInsights {
  ZoneInsights._();

  static const _averageSpeedKmh = {
    VehicleType.bike: 14.0,
    VehicleType.motorbike: 28.0,
    VehicleType.car: 24.0,
    VehicleType.van: 20.0,
  };

  /// Largest radius we advise for each vehicle.
  static const recommendedMaxRadiusKm = {
    VehicleType.bike: 5.0,
    VehicleType.motorbike: 20.0,
    VehicleType.car: 30.0,
    VehicleType.van: 40.0,
  };

  /// Smallest radius the slider allows.
  static const minRadiusKm = 1.0;

  /// Largest radius the slider allows: beyond it, deliveries are too long
  /// for the vehicle to be dispatched at all.
  static const _maxRadiusKm = {
    VehicleType.bike: 10.0,
    VehicleType.motorbike: 30.0,
    VehicleType.car: 40.0,
    VehicleType.van: 50.0,
  };

  /// Radius proposed first, a typical city range for the vehicle.
  static const _defaultRadiusKm = {
    VehicleType.bike: 3.0,
    VehicleType.motorbike: 8.0,
    VehicleType.car: 10.0,
    VehicleType.van: 15.0,
  };

  static double maxRadiusKm(VehicleType? vehicle) =>
      vehicle == null ? 40 : _maxRadiusKm[vehicle]!;

  static double defaultRadiusKm(VehicleType? vehicle) =>
      vehicle == null ? 10 : _defaultRadiusKm[vehicle]!;

  /// Slider steps: 0.5 km up to 10 km, then 1 km.
  static double snapRadius(double km) {
    final snapped = km <= 10 ? (km * 2).round() / 2 : km.roundToDouble();
    return snapped.clamp(minRadiusKm, double.infinity).toDouble();
  }

  /// Roads are longer than a straight line: about 1.3 × in town.
  static const _roadFactor = 1.3;

  /// Time to cross the whole zone by road with [vehicle].
  static Duration crossingTime(VehicleType vehicle, double radiusKm) {
    final km = radiusKm * 2 * _roadFactor;
    final hours = km / _averageSpeedKmh[vehicle]!;
    return Duration(minutes: (hours * 60).round());
  }

  /// Advice when the radius is too large for the vehicle, or null.
  static String? radiusAdvice(VehicleType? vehicle, double radiusKm) {
    if (vehicle == null) return null;
    final max = recommendedMaxRadiusKm[vehicle]!;
    if (radiusKm <= max) return null;
    return 'Rayon large pour un ${vehicle.label.toLowerCase()} : nous '
        'conseillons ${max.toStringAsFixed(0)} km maximum pour garder des '
        'livraisons rapides.';
  }

  static String formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0
        ? '$hours h'
        : '$hours h ${rest.toString().padLeft(2, '0')}';
  }

  static String formatArea(ServiceZone zone) {
    final area = zone.areaKm2;
    return area < 10 ? '${area.toStringAsFixed(1)} km²' : '${area.round()} km²';
  }
}
