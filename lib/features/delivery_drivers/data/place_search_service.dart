import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/tunisia.dart';

/// A place returned by the search box of the zone picker.
class PlaceSuggestion {
  const PlaceSuggestion({
    required this.title,
    required this.subtitle,
    required this.latitude,
    required this.longitude,
  });

  final String title;
  final String subtitle;
  final double latitude;
  final double longitude;
}

/// What lies under a point of the map.
class PlaceDetails {
  const PlaceDetails({
    required this.label,
    this.delegation,
    this.governorate,
    this.countryCode,
  });

  /// Short name, e.g. « La Marsa, Tunis ».
  final String label;
  final String? delegation;
  final String? governorate;

  /// ISO code in lower case, `tn` for Tunisia.
  final String? countryCode;

  bool get inTunisia =>
      countryCode == null || countryCode == Tunisia.countryCode;
}

/// Free geocoding with OpenStreetMap Nominatim (no API key), limited to
/// Tunisia.
///
/// Nominatim's usage policy asks for an identifying User-Agent and at most
/// one request per second, so the picker debounces typing before calling
/// [search]. For production traffic, switch [_host] to a paid or self-hosted
/// geocoder with the same JSON format.
class PlaceSearchService {
  PlaceSearchService({http.Client? client}) : _client = client ?? http.Client();

  static const _host = 'nominatim.openstreetmap.org';
  static const _headers = {'User-Agent': 'ResiDry-Driver/1.0 (Flutter app)'};

  final http.Client _client;

  Future<List<PlaceSuggestion>> search(String query) async {
    final text = query.trim();
    if (text.length < 2) return const [];
    final uri = Uri.https(_host, '/search', {
      'q': text,
      'format': 'jsonv2',
      'limit': '6',
      'accept-language': 'fr',
      'countrycodes': Tunisia.countryCode,
      'viewbox':
          '${Tunisia.west},${Tunisia.north},${Tunisia.east},${Tunisia.south}',
      'bounded': '1',
    });
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return const [];
    final rows = jsonDecode(response.body);
    if (rows is! List) return const [];
    return rows.whereType<Map<String, dynamic>>().map((row) {
      final display = row['display_name'] as String? ?? '';
      final parts = display.split(', ')..removeWhere((p) => p == 'Tunisie');
      final name = (row['name'] as String?)?.trim();
      return PlaceSuggestion(
        title: name == null || name.isEmpty ? parts.first : name,
        subtitle: parts.skip(1).take(3).join(', '),
        latitude: double.tryParse('${row['lat']}') ?? 0,
        longitude: double.tryParse('${row['lon']}') ?? 0,
      );
    }).toList();
  }

  /// The area around a point: short name, delegation and governorate.
  Future<PlaceDetails?> reverse(double latitude, double longitude) async {
    final uri = Uri.https(_host, '/reverse', {
      'lat': '$latitude',
      'lon': '$longitude',
      'format': 'jsonv2',
      'zoom': '14',
      'accept-language': 'fr',
    });
    try {
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      if (body is! Map<String, dynamic>) return null;
      final address = body['address'];
      if (address is! Map) {
        final name = body['name'] as String?;
        return name == null ? null : PlaceDetails(label: name);
      }
      final local =
          address['suburb'] ??
          address['neighbourhood'] ??
          address['village'] ??
          address['town'] ??
          address['city'];
      final city = address['city'] ?? address['town'];
      final governorate = cleanAdminName(
        (address['state'] ?? address['province']) as String?,
      );
      final delegation = cleanAdminName(
        (address['county'] ?? address['state_district']) as String?,
      );
      final place = local ?? city ?? delegation ?? governorate;
      final area = city ?? governorate;
      final label = place != null && area != null && place != area
          ? '$place, $area'
          : '${place ?? area ?? body['name'] ?? ''}';
      return PlaceDetails(
        label: label,
        delegation: delegation,
        governorate: governorate,
        countryCode: (address['country_code'] as String?)?.toLowerCase(),
      );
    } catch (_) {
      return null;
    }
  }

  /// « Gouvernorat de Tunis » → « Tunis », « Délégation La Marsa » →
  /// « La Marsa ».
  static String? cleanAdminName(String? name) {
    if (name == null) return null;
    final cleaned = name
        .replaceFirst(
          RegExp(
            r'^(Gouvernorat|Délégation|Delegation|Mutamadiyat|Wilayat)'
            r"(\s+(de la|de l’|de l'|des|de|du|d’|d'))?\s*",
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }
}
