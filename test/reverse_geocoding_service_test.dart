import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:ttttttteee/features/residents/data/reverse_geocoding_service.dart';

class _FakeClient extends http.BaseClient {
  _FakeClient(this.response);

  final http.Response response;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream<List<int>>.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}

void main() {
  test('reverse geocoding extracts display name and city', () async {
    final service = ReverseGeocodingService(
      client: _FakeClient(
        http.Response(
          '{"display_name":"12 Avenue Test, Tunis","address":{"city":"Tunis"}}',
          200,
        ),
      ),
    );
    addTearDown(service.dispose);

    final result = await service.reverse(const LatLng(36.8, 10.1));

    expect(result.address, '12 Avenue Test, Tunis');
    expect(result.city, 'Tunis');
  });

  test('reverse geocoding reports an HTTP failure', () async {
    final service = ReverseGeocodingService(
      client: _FakeClient(http.Response('unavailable', 503)),
    );
    addTearDown(service.dispose);

    expect(
      () => service.reverse(const LatLng(36.8, 10.1)),
      throwsA(isA<StateError>()),
    );
  });
}
