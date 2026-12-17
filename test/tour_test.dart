import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:ttttttteee/features/delivery_drivers/data/ai_assistant_service.dart';
import 'package:ttttttteee/features/delivery_drivers/data/driver_tracking_service.dart';
import 'package:ttttttteee/features/delivery_drivers/data/mission_repository.dart';
import 'package:ttttttteee/features/delivery_drivers/data/tour_plan_store.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/mission_stops.dart';
import 'package:ttttttteee/features/delivery_drivers/models/mission.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/map/driver_map_page.dart';

const config = AiConfig(url: 'https://demo.trycloudflare.com', key: 'k');
final day = DateTime(2026, 12, 16);

Mission mission(
  String id, {
  required int hour,
  MissionType type = MissionType.collecte,
  MissionStatus status = MissionStatus.assignee,
  double lat = 36.81,
  double lng = 10.18,
  bool laundry = true,
}) => Mission(
  id: id,
  driverId: 'u1',
  type: type,
  status: status,
  lockerId: 'locker-$id',
  residenceId: 'res-$id',
  residentName: 'Résident $id',
  apartment: 'A-$id',
  timeWindowStart: DateTime(2026, 12, 16, hour),
  timeWindowEnd: DateTime(2026, 12, 16, hour + 1),
  createdAt: DateTime(2026, 12, 16, 7),
  latitude: lat,
  longitude: lng,
  residenceName: 'Résidence $id',
  laundryName: laundry ? 'Blanchisserie Express' : null,
  laundryLatitude: laundry ? 36.79 : null,
  laundryLongitude: laundry ? 10.19 : null,
);

Map<String, dynamic> tourAnswer() => {
  'ok': true,
  'task': 'tour',
  'result': {
    'order': ['m3', 'm1', 'm2'],
    'stops': [
      {
        'id': 'm3',
        'rank': 1,
        'eta': '09:05',
        'late_min': 0,
        'wait_min': 0,
        'leg_km': 2.6,
        'leg_min': 5,
      },
      {
        'id': 'm1',
        'rank': 2,
        'eta': '09:20',
        'late_min': 0,
        'wait_min': 0,
        'leg_km': 3.1,
        'leg_min': 6,
      },
      {
        'id': 'm2',
        'rank': 3,
        'eta': '10:02',
        'late_min': 0,
        'wait_min': 3,
        'leg_km': 4.0,
        'leg_min': 7,
      },
    ],
    'total_km': 9.7,
    'drive_min': 18,
    'end': '10:07',
    'late_count': 0,
    'late_min': 0,
    'usual': {
      'order': ['m1', 'm2', 'm3'],
      'end': '10:20',
      'total_km': 14.1,
      'late_count': 1,
    },
    'gain_min': 13,
    'gain_km': 4.4,
    'source': 'osrm',
    'summary': 'Commencez par la Résidence m3, toute proche.',
    'tips': [
      {'id': 'm3', 'tip': 'Partez maintenant, c’est à 5 minutes.'},
    ],
    'explained': true,
  },
};

void main() {
  tearDown(TourPlanStore.instance.clear);

  test('reads the plan sent by n8n', () {
    final plan = TourPlan.fromJson(
      tourAnswer()['result'] as Map<String, dynamic>,
      at: day,
    );
    expect(plan.order, ['m3', 'm1', 'm2']);
    expect(plan.stops['m3']!.eta, '09:05');
    expect(plan.stops['m3']!.tip, 'Partez maintenant, c’est à 5 minutes.');
    expect(plan.stops['m1']!.tip, isNull);
    expect(plan.gainKm, 4.4);
    expect(plan.usualLateCount, 1);
    expect(plan.fromRoads, isTrue);
    expect(plan.changesOrder, isTrue);
  });

  test('sends open stops where the driver goes next, without names', () async {
    late Map<String, dynamic> sent;
    final service = AiAssistantService(
      config: () async => config,
      client: MockClient((request) async {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response.bytes(utf8.encode(jsonEncode(tourAnswer())), 200);
      }),
    );
    await service.planTour(
      latitude: 36.8,
      longitude: 10.18,
      now: DateTime(2026, 12, 16, 8, 30),
      bike: true,
      missions: [
        mission('m1', hour: 9),
        // A delivery not yet picked up: first to the laundry.
        mission('m2', hour: 10, type: MissionType.livraison),
        mission('m3', hour: 11, status: MissionStatus.terminee),
      ],
    );
    expect(sent['task'], 'tour');
    expect(sent['profile'], 'bike');
    expect(sent['now'], '08:30');
    final stops = (sent['stops'] as List).cast<Map<String, dynamic>>();
    expect(stops.map((s) => s['id']), ['m1', 'm2']); // m3 is done.
    expect(stops[0]['step'], 'residence');
    expect(stops[0]['start'], '09:00');
    expect(stops[1]['step'], 'laundry');
    expect(stops[1]['lat'], 36.79);
    expect(jsonEncode(sent).contains('Résident'), isFalse);
  });

  test('the map follows the optimized order, done missions first', () {
    final missions = [
      mission('m1', hour: 9),
      mission('m2', hour: 10),
      mission('m3', hour: 11),
      mission('m0', hour: 8, status: MissionStatus.terminee),
    ];
    final usual = MapRoute.build(missions, null);
    expect(usual.stops.map((s) => s.mission.id), ['m0', 'm1', 'm2', 'm3']);

    final route = MapRoute.build(missions, null, order: ['m3', 'm1', 'm2']);
    expect(route.stops.map((s) => s.mission.id), ['m0', 'm3', 'm1', 'm2']);
    expect(route.stops.map((s) => s.rank), [1, 2, 3, 4]);
    expect(route.next!.mission.id, 'm3');
  });

  test('a delivery is drawn at the laundry until the driver leaves', () {
    final m = mission('m1', hour: 9, type: MissionType.livraison);
    final route = MapRoute.build([m], null);
    expect(route.stops.single.point, const LatLng(36.79, 10.19));
    expect(m.currentStop!.kind, StopKind.laundry);
  });

  testWidgets('optimize on the map, then the GPS goes to step 1', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final db = FakeFirebaseFirestore();
    final repository = MissionRepository(firestore: db);
    for (final m in [
      mission('m1', hour: 9, lat: 36.81),
      mission('m2', hour: 10, lat: 36.82),
      mission('m3', hour: 11, lat: 36.80),
    ]) {
      await db.collection('missions').doc(m.id).set(m.toMap());
    }
    await db.collection('drivers').doc('u1').set({
      'vehicle_type': 'car',
      'location': {'geopoint': const GeoPoint(36.805, 10.18)},
    });

    final stopsOpened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DriverMapPage(
            uid: 'u1',
            missions: repository,
            tracking: DriverTrackingService(firestore: db, uid: () => 'u1'),
            firestore: db,
            clock: () => DateTime(2026, 12, 16, 8, 30),
            ai: AiAssistantService(
              config: () async => config,
              client: MockClient(
                (_) async => http.Response.bytes(
                  utf8.encode(jsonEncode(tourAnswer())),
                  200,
                ),
              ),
            ),
            navigate: (stop, {arrivalActionLabel, onArrivalAction}) async {
              stopsOpened.add(stop.title);
            },
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(
      find.textContaining('Prochaine : Collecte · Résident m1'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('map-optimize')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Ordre optimisé par l’IA'), findsOneWidget);
    expect(
      find.textContaining('Prochaine : Collecte · Résident m3'),
      findsOneWidget,
    );
    expect(find.text('Partez maintenant, c’est à 5 minutes.'), findsOneWidget);
    expect(find.text('−4,4 km'), findsOneWidget);
    expect(find.text('0 retard'), findsOneWidget);

    await tester.tap(find.byKey(const Key('map-gps-next')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(stopsOpened, ['Résidence m3']);

    // Details, then back to the usual order.
    await tester.tap(find.byKey(const Key('tour-plan-banner')));
    await tester.pumpAndSettle();
    expect(find.text('Tournée optimisée'), findsOneWidget);
    await tester.tap(find.text('Revenir à l’ordre des créneaux'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Ordre optimisé par l’IA'), findsNothing);
    expect(
      find.textContaining('Prochaine : Collecte · Résident m1'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
