import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:ttttttteee/features/delivery_drivers/data/driver_location_service.dart';
import 'package:ttttttteee/features/delivery_drivers/data/driver_tracking_service.dart';
import 'package:ttttttteee/features/delivery_drivers/models/mission.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/map/driver_map_page.dart';

class _FakeLocation extends DriverLocationService {
  const _FakeLocation({this.ok = true});

  final bool ok;

  @override
  Future<LocationResult> currentPosition() async => ok
      ? LocationResult.success(
          Position(
            latitude: 36.80,
            longitude: 10.18,
            timestamp: DateTime(2026, 12, 15, 9),
            accuracy: 5,
            altitude: 0,
            altitudeAccuracy: 0,
            heading: 90,
            headingAccuracy: 0,
            speed: 0,
            speedAccuracy: 0,
          ),
        )
      : const LocationResult.failure(LocationIssue.serviceDisabled);
}

void main() {
  late FakeFirebaseFirestore db;
  late StreamController<TrackedPosition> gps;
  late DateTime now;

  DriverTrackingService service({bool ok = true}) => DriverTrackingService(
    firestore: db,
    uid: () => 'u1',
    positions: (_) => gps.stream,
    locationService: _FakeLocation(ok: ok),
    clock: () => now,
  );

  TrackedPosition at(double lat, double lng, {double speed = 4}) =>
      TrackedPosition(
        latitude: lat,
        longitude: lng,
        timestamp: now,
        speed: speed,
      );

  setUp(() async {
    db = FakeFirebaseFirestore();
    gps = StreamController<TrackedPosition>();
    now = DateTime(2026, 12, 15, 9);
    await db.collection('drivers').doc('u1').set({'full_name': 'Aa'});
  });

  // Not awaited: close() only completes once someone has listened.
  tearDown(() {
    gps.close();
  });

  Future<List<Map<String, dynamic>>> history() async =>
      (await db
              .collection('drivers')
              .doc('u1')
              .collection('positions')
              .orderBy('timestamp')
              .get())
          .docs
          .map((d) => d.data())
          .toList();

  test('sends at start, then at most one point every 20 s', () async {
    final tracking = service();
    expect(await tracking.start(), isTrue);
    expect(tracking.state, TrackingState.on);
    expect(await history(), hasLength(1));

    now = now.add(const Duration(seconds: 5));
    gps.add(at(36.81, 10.19)); // Too soon: not sent.
    await pumpEventQueue();
    expect(await history(), hasLength(1));
    expect(tracking.lastPosition?.latitude, 36.81);

    now = now.add(const Duration(seconds: 16)); // 21 s after the first.
    gps.add(at(36.82, 10.20, speed: 6.5));
    await pumpEventQueue();

    final points = await history();
    expect(points, hasLength(2));
    expect(points.last['lat'], 36.82);
    expect(points.last['lng'], 10.20);
    expect(points.last['speed'], 6.5);
    expect(points.last['timestamp'], isA<Timestamp>());

    final driver = (await db.collection('drivers').doc('u1').get()).data()!;
    final location = driver['location'] as Map<String, dynamic>;
    expect(location['geopoint'], const GeoPoint(36.82, 10.20));
    expect(location['updated_at'], isNotNull);
    expect(driver['full_name'], 'Aa'); // Rest of the profile untouched.

    await tracking.stop();
    expect(tracking.state, TrackingState.off);
    now = now.add(const Duration(minutes: 1));
    expect(gps.hasListener, isFalse); // Stream (and service) stopped.
  });

  test('does not start when location is off', () async {
    final tracking = service(ok: false);
    expect(await tracking.start(), isFalse);
    expect(tracking.state, TrackingState.failed);
    expect(tracking.error, LocationIssue.serviceDisabled.message);
    expect(await history(), isEmpty);
  });

  test('map route joins the day in order, from the driver', () {
    Mission m(
      String id,
      int hour,
      MissionStatus status, {
      double? lat,
      double? lng,
    }) => Mission.fromMap(id, {
      'status': status.id,
      'time_window_start': Timestamp.fromDate(DateTime(2026, 12, 15, hour)),
      'time_window_end': Timestamp.fromDate(DateTime(2026, 12, 15, hour + 1)),
      if (lat != null) 'location': GeoPoint(lat, lng!),
    });

    final route = MapRoute.build([
      m('c', 14, MissionStatus.assignee, lat: 36.83, lng: 10.20),
      m('a', 9, MissionStatus.terminee, lat: 36.81, lng: 10.18),
      m('x', 10, MissionStatus.annulee, lat: 36.90, lng: 10.30),
      m('b', 11, MissionStatus.enRoute, lat: 36.82, lng: 10.19),
      m('n', 16, MissionStatus.assignee),
    ], const LatLng(36.815, 10.185));

    expect(route.stops.map((s) => s.mission.id), ['a', 'b', 'c']);
    expect(route.stops.map((s) => s.rank), [1, 2, 3]);
    expect(route.dayLine, hasLength(3));
    // Driver, then the two missions not finished.
    expect(route.remainingLine, [
      const LatLng(36.815, 10.185),
      const LatLng(36.82, 10.19),
      const LatLng(36.83, 10.20),
    ]);
    expect(route.next?.mission.id, 'b');
    expect(route.distanceToNextKm, closeTo(0.71, 0.05));
    expect(route.withoutLocation, 1);
  });
}
