import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class LaundryApiException implements Exception {
  const LaundryApiException(this.code);
  final String code;
}

/// Client of the Laundry API (`laundry_api/`), which owns the Stripe and Brevo
/// keys. The application only knows its public address:
/// `flutter run --dart-define=LAUNDRY_API_URL=https://...`
class LaundryApi {
  LaundryApi({
    String? baseUrl,
    http.Client? client,
    Future<String?> Function()? token,
  }) : baseUrl = (baseUrl ?? const String.fromEnvironment('LAUNDRY_API_URL'))
           .replaceAll(RegExp(r'/+$'), ''),
       _client = client ?? http.Client(),
       _token =
           token ??
           (() async => FirebaseAuth.instance.currentUser?.getIdToken());

  final String baseUrl;
  final http.Client _client;
  final Future<String?> Function() _token;
  bool get enabled => baseUrl.isNotEmpty;

  Future<Map<String, dynamic>> _call(String method, String path) async {
    if (!enabled) throw const LaundryApiException('not_configured');
    try {
      final token = await _token();
      if (token == null) throw const LaundryApiException('sign_in_required');
      final request = http.Request(
        method,
        Uri.parse('$baseUrl/api/laundry$path'),
      )..headers['Authorization'] = 'Bearer $token';
      final response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 25)),
      );
      final body = response.body.isEmpty ? null : jsonDecode(response.body);
      if (response.statusCode >= 400) {
        throw LaundryApiException(
          body is Map && body['error'] is String
              ? body['error'] as String
              : 'server_error',
        );
      }
      return body is Map ? Map<String, dynamic>.from(body) : const {};
    } on LaundryApiException {
      rethrow;
    } catch (_) {
      throw const LaundryApiException('connection_failed');
    }
  }

  Future<LaundryPaymentQuote> quote(String laundryId) async =>
      LaundryPaymentQuote.fromJson(
        await _call('GET', '/requests/${Uri.encodeComponent(laundryId)}/quote'),
      );

  /// Returns the Stripe-hosted page. Card details never reach the application.
  Future<Uri> checkout(String laundryId) async {
    final result = await _call(
      'POST',
      '/requests/${Uri.encodeComponent(laundryId)}/checkout',
    );
    final url = Uri.tryParse(result['url'] as String? ?? '');
    if (url == null ||
        url.scheme != 'https' ||
        url.host != 'checkout.stripe.com') {
      throw const LaundryApiException('invalid_response');
    }
    return url;
  }

  Future<String> refreshPayment(String laundryId) async =>
      (await _call(
            'POST',
            '/requests/${Uri.encodeComponent(laundryId)}/payment/refresh',
          ))['state']
          as String? ??
      'pending';

  Future<void> notify(String eventId) =>
      _call('POST', '/events/${Uri.encodeComponent(eventId)}/notify');
}

class LaundryPaymentQuote {
  const LaundryPaymentQuote({
    required this.totalMillimes,
    required this.chargeMinor,
    required this.chargeCurrency,
    required this.available,
  });
  final int totalMillimes, chargeMinor;
  final String chargeCurrency;
  final bool available;

  factory LaundryPaymentQuote.fromJson(Map<String, dynamic> json) =>
      LaundryPaymentQuote(
        totalMillimes: json['totalMillimes'] as int,
        chargeMinor: json['chargeMinor'] as int? ?? 0,
        chargeCurrency: json['chargeCurrency'] as String? ?? 'eur',
        available: json['available'] == true,
      );
}
