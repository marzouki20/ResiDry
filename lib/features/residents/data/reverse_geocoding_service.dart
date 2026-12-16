import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class ReverseGeocodedAddress {
  const ReverseGeocodedAddress({required this.address, required this.city});

  final String address;
  final String city;
}

/// Uses the public Nominatim endpoint only for explicit map selections.
class ReverseGeocodingService {
  ReverseGeocodingService({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;
  DateTime? _lastRequest;

  Future<ReverseGeocodedAddress> reverse(LatLng point) async {
    final previous = _lastRequest;
    if (previous != null) {
      final elapsed = DateTime.now().difference(previous);
      if (elapsed < const Duration(seconds: 1)) {
        await Future<void>.delayed(const Duration(seconds: 1) - elapsed);
      }
    }
    _lastRequest = DateTime.now();

    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': point.latitude.toString(),
      'lon': point.longitude.toString(),
      'zoom': '18',
      'addressdetails': '1',
    });
    final response = await _client
        .get(
          uri,
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'ResiDry/1.0 (com.residry.app)',
          },
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw StateError(
        'Reverse geocoding failed (HTTP ${response.statusCode}).',
      );
    }

    final payload = jsonDecode(response.body);
    if (payload is! Map<String, dynamic>) {
      throw const FormatException('Invalid reverse geocoding response.');
    }
    final address = (payload['display_name'] as String?)?.trim() ?? '';
    final components = payload['address'];
    final details = components is Map<String, dynamic>
        ? components
        : const <String, dynamic>{};
    final city =
        [
              details['city'],
              details['town'],
              details['village'],
              details['municipality'],
              details['county'],
              details['state_district'],
            ]
            .whereType<String>()
            .map((value) => value.trim())
            .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    if (address.isEmpty || city.isEmpty) {
      throw const FormatException(
        'No complete address was found for this location.',
      );
    }
    return ReverseGeocodedAddress(address: address, city: city);
  }

  void dispose() => _client.close();
}
