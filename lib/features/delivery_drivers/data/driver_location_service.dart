import 'package:geolocator/geolocator.dart';
import 'package:location/location.dart' as loc;

/// Why the phone position could not be read, in words the driver can act on.
enum LocationIssue {
  serviceDisabled(
    'La localisation est désactivée. Activez-la pour choisir votre zone.',
  ),
  denied('Autorisez ResiDry à accéder à votre position.'),
  deniedForever(
    'La localisation est bloquée. Autorisez-la dans les réglages de l’application.',
  ),
  unavailable('Position introuvable pour le moment. Réessayez à l’extérieur.');

  const LocationIssue(this.message);
  final String message;
}

class LocationResult {
  const LocationResult.success(this.position) : issue = null;
  const LocationResult.failure(this.issue) : position = null;

  final Position? position;
  final LocationIssue? issue;

  bool get ok => position != null;
}

/// Turns location on, asks for permission (once) and reads the position.
class DriverLocationService {
  const DriverLocationService();

  /// When location is off, shows Android's own "turn on location" dialog
  /// (Location Accuracy) inside the app, instead of sending the driver to
  /// the system settings.
  Future<bool> _ensureServiceEnabled() async {
    if (await Geolocator.isLocationServiceEnabled()) return true;
    try {
      return await loc.Location().requestService();
    } catch (_) {
      return false;
    }
  }

  Future<LocationResult> currentPosition() async {
    try {
      if (!await _ensureServiceEnabled()) {
        return const LocationResult.failure(LocationIssue.serviceDisabled);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        return const LocationResult.failure(LocationIssue.deniedForever);
      }
      if (permission == LocationPermission.denied) {
        return const LocationResult.failure(LocationIssue.denied);
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return LocationResult.success(position);
    } catch (_) {
      return const LocationResult.failure(LocationIssue.unavailable);
    }
  }

  Future<void> openSettings() => Geolocator.openAppSettings();

  Future<void> openLocationSettings() => Geolocator.openLocationSettings();
}
