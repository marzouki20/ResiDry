import 'dart:async';
import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:ttttttteee/features/delivery_drivers/data/driver_tracking_service.dart';
import 'package:ttttttteee/features/delivery_drivers/data/mission_repository.dart';
import 'package:ttttttteee/features/delivery_drivers/data/route_service.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/mission_stops.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/navigation_progress.dart';
import 'package:ttttttteee/features/delivery_drivers/models/mission.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/missions/mission_detail_page.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/navigation/navigation_page.dart';

/// A route going north ~1.1 km on « Avenue Habib Bourguiba », then right
/// ~0.9 km on « Rue de Marseille », ending at [end].
const start = LatLng(36.8000, 10.1800);
const corner = LatLng(36.8100, 10.1800);
const end = LatLng(36.8100, 10.1900);

Map<String, dynamic> osrmBody() {
  final d1 = const Distance().as(LengthUnit.Meter, start, corner);
  final d2 = const Distance().as(LengthUnit.Meter, corner, end);
  List<double> c(LatLng p) => [p.longitude, p.latitude];
  return {
    'code': 'Ok',
    'routes': [
      {
        'distance': d1 + d2,
        'duration': 240.0,
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            c(start),
            c(const LatLng(36.8050, 10.1800)),
            c(corner),
            c(const LatLng(36.8100, 10.1850)),
            c(end),
          ],
        },
        'legs': [
          {
            'steps': [
              {
                'distance': d1,
                'name': 'Avenue Habib Bourguiba',
                'maneuver': {
                  'type': 'depart',
                  'modifier': 'straight',
                  'location': c(start),
                },
              },
              {
                'distance': d2,
                'name': 'Rue de Marseille',
                'maneuver': {
                  'type': 'turn',
                  'modifier': 'right',
                  'location': c(corner),
                },
              },
              {
                'distance': 0,
                'name': 'Rue de Marseille',
                'maneuver': {
                  'type': 'arrive',
                  'modifier': 'left',
                  'location': c(end),
                },
              },
            ],
          },
        ],
      },
    ],
  };
}

TrackedPosition fix(LatLng p, {double? heading, double speed = 8}) =>
    TrackedPosition(
      latitude: p.latitude,
      longitude: p.longitude,
      timestamp: DateTime(2026, 12, 16, 10),
      speed: speed,
      accuracy: 5,
      heading: heading,
    );

Mission mission({
  MissionType type = MissionType.collecte,
  MissionStatus status = MissionStatus.acceptee,
}) => Mission(
  id: 'm1',
  driverId: 'u1',
  type: type,
  status: status,
  lockerId: 'locker-A1',
  residenceId: 'res-1',
  residentName: 'Sarra',
  apartment: 'B-204',
  timeWindowStart: DateTime(2026, 12, 16, 9),
  timeWindowEnd: DateTime(2026, 12, 16, 10),
  createdAt: DateTime(2026, 12, 16, 7),
  latitude: end.latitude,
  longitude: end.longitude,
  residenceName: 'Résidence Les Jasmins',
  residenceAddress: 'Les Berges du Lac, Tunis',
  lockerLocation: 'Hall bloc B',
  laundryName: 'Blanchisserie Express',
  laundryAddress: 'Charguia, Ariana',
  laundryLatitude: start.latitude,
  laundryLongitude: start.longitude,
);

void main() {
  group('Route service', () {
    test('asks OSRM for the vehicle profile and reads the steps', () async {
      late Uri asked;
      final service = RouteService(
        client: MockClient((request) async {
          asked = request.url;
          return http.Response(jsonEncode(osrmBody()), 200);
        }),
      );
      final route = await service.route(start, end, profile: RouteProfile.bike);
      expect(asked.host, 'routing.openstreetmap.de');
      expect(asked.path, startsWith('/routed-bike/route/v1/driving/'));
      expect(asked.path, endsWith('10.18,36.8;10.19,36.81'));
      expect(asked.queryParameters['steps'], 'true');
      expect(route.points, hasLength(5));
      expect(route.steps, hasLength(3));
      expect(route.steps[1].startM, closeTo(route.steps[0].distanceM, 0.01));
      expect(
        route.steps[1].instruction,
        'Tournez à droite sur Rue de Marseille',
      );
      expect(route.steps[2].instruction, 'Vous êtes arrivé, à gauche');
    });

    test('explains errors in French', () async {
      Future<Object?> fail(http.Response response) async {
        try {
          await RouteService(client: MockClient((_) async => response))
              .route(start, end);
          return null;
        } on RouteException catch (error) {
          return error.message;
        }
      }

      expect(
        await fail(http.Response('{"code":"NoRoute"}', 400)),
        'Aucune route trouvée vers cette adresse.',
      );
      expect(
        await fail(http.Response('slow down', 429)),
        contains('Trop de demandes'),
      );
    });

    test('bikes use cycle paths, other vehicles the roads', () {
      expect(RouteProfile.forVehicle('bike'), RouteProfile.bike);
      expect(RouteProfile.forVehicle('van'), RouteProfile.car);
      expect(RouteProfile.forVehicle(null), RouteProfile.car);
    });

    test('roundabout and other maneuvers read naturally', () {
      NavStep step(
        String type,
        String modifier, {
        int? exit,
        String name = '',
      }) => NavStep(
        location: start,
        type: type,
        modifier: modifier,
        name: name,
        distanceM: 0,
        startM: 0,
        exit: exit,
      );
      expect(
        step('roundabout', 'right', exit: 2, name: 'Rue X').instruction,
        'Au rond-point, prenez la 2e sortie sur Rue X',
      );
      expect(
        step('roundabout', 'right', exit: 1).instruction,
        'Au rond-point, prenez la 1re sortie',
      );
      expect(step('turn', 'slight left').instruction, 'Serrez à gauche');
      expect(step('continue', 'uturn').instruction, 'Faites demi-tour');
      expect(
        step('end of road', 'left', name: 'Rue Y').instruction,
        'Au bout de la route, tournez à gauche sur Rue Y',
      );
    });
  });

  group('Navigation progress', () {
    final route = NavRoute.fromOsrm(osrmBody());

    test('tells the next turn and what is left', () {
      final p = NavigationProgress.locate(
        route,
        const LatLng(36.8050, 10.18005),
      );
      expect(p.isOffRoute, isFalse);
      expect(p.next!.instruction, 'Tournez à droite sur Rue de Marseille');
      expect(p.toNextM, closeTo(556, 15));
      expect(p.remainingM, closeTo(556 + 892, 25));
      expect(p.remainingS, closeTo(240 * p.remainingM / route.distanceM, 1));
      expect(p.arrived, isFalse);
    });

    test('after the turn, the next step is the arrival', () {
      final p = NavigationProgress.locate(
        route,
        const LatLng(36.8100, 10.1870),
      );
      expect(p.next!.isArrival, isTrue);
      expect(p.segmentIndex, 3);
    });

    test('detects leaving the route and arriving', () {
      final away = NavigationProgress.locate(
        route,
        const LatLng(36.8050, 10.1830),
      );
      expect(away.isOffRoute, isTrue);
      final there = NavigationProgress.locate(
        route,
        const LatLng(36.81001, 10.18995),
      );
      expect(there.arrived, isTrue);
    });

    test('formats distances and durations', () {
      expect(formatNavDistance(42), '40 m');
      expect(formatNavDistance(368), '350 m');
      expect(formatNavDistance(1260), '1,3 km');
      expect(formatNavDistance(15400), '15 km');
      expect(formatNavDuration(30), '1 min');
      expect(formatNavDuration(3900), '1 h 05');
    });
  });

  group('Mission stops', () {
    test('a collect goes to the residence, then to the laundry', () {
      final m = mission();
      expect(m.stops.map((s) => s.kind), [
        StopKind.residence,
        StopKind.laundry,
      ]);
      expect(m.stops.first.action, 'Récupérer à');
      expect(m.stops.first.detail, 'Casier locker-A1 · Hall bloc B');
      expect(m.currentStop!.kind, StopKind.residence);
      expect(
        m.copyWith(status: MissionStatus.arrivee).currentStop!.kind,
        StopKind.laundry,
      );
      expect(m.copyWith(status: MissionStatus.terminee).currentStop, isNull);
    });

    test('a delivery picks up at the laundry first', () {
      final m = mission(type: MissionType.livraison);
      expect(m.stops.map((s) => s.kind), [
        StopKind.laundry,
        StopKind.residence,
      ]);
      expect(m.stops.first.action, 'Récupérer à');
      expect(m.currentStop!.kind, StopKind.laundry);
      expect(
        m.copyWith(status: MissionStatus.enRoute).currentStop!.kind,
        StopKind.residence,
      );
    });

    test('residence and laundry are saved in Firestore', () {
      final map = mission().toMap();
      expect(map['residence_name'], 'Résidence Les Jasmins');
      expect(map['locker_location'], 'Hall bloc B');
      expect((map['laundry'] as Map)['name'], 'Blanchisserie Express');
      final back = Mission.fromMap('m1', map);
      expect(back.laundryLatitude, start.latitude);
      expect(back.residenceAddress, 'Les Berges du Lac, Tunis');
    });
  });

  testWidgets('the GPS guides the driver and confirms the arrival', (
    tester,
  ) async {
    final positions = StreamController<TrackedPosition>();
    var arrivedConfirmed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: NavigationPage(
          destination: end,
          title: 'Résidence Les Jasmins',
          address: 'Les Berges du Lac',
          routeService: RouteService(
            client: MockClient(
              (_) async => http.Response(jsonEncode(osrmBody()), 200),
            ),
          ),
          currentPosition: () async => fix(start, heading: 0),
          positions: () => positions.stream,
          arrivalActionLabel: 'Je suis arrivé au casier',
          onArrivalAction: () async => arrivedConfirmed = true,
          clock: () => DateTime(2026, 12, 16, 10),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(
      tester.widget<Text>(find.byKey(const Key('nav-instruction'))).data,
      'Tournez à droite sur Rue de Marseille',
    );
    expect(find.textContaining('4 min'), findsOneWidget);
    expect(find.textContaining('10:04'), findsOneWidget);

    positions.add(fix(const LatLng(36.8100, 10.1860), heading: 90));
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      tester.widget<Text>(find.byKey(const Key('nav-instruction'))).data,
      'Vous êtes arrivé, à gauche',
    );

    positions.add(fix(end, heading: 90, speed: 0));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Vous êtes arrivé'), findsOneWidget);
    await tester.tap(find.text('Je suis arrivé au casier'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(arrivedConfirmed, isTrue);

    unawaited(positions.close());
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the GPS explains when the location is off', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NavigationPage(
          destination: end,
          title: 'Résidence',
          currentPosition: () async => throw const NavLocationException(
            'La localisation du téléphone est désactivée.',
            openSettings: true,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      find.text('La localisation du téléphone est désactivée.'),
      findsOneWidget,
    );
    expect(find.text('Réessayer'), findsOneWidget);
    expect(find.text('Ouvrir les réglages'), findsOneWidget);
  });

  testWidgets(
    'mission detail starts the GPS to the locker and moves the steps',
    (tester) async {
      final firestore = FakeFirebaseFirestore();
      final repository = MissionRepository(firestore: firestore);
      await firestore.collection('missions').doc('m1').set(mission().toMap());
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      MissionStop? opened;
      String? label;
      Future<void> Function()? confirm;
      await tester.pumpWidget(
        MaterialApp(
          home: MissionDetailPage(
            missionId: 'm1',
            repository: repository,
            clock: () => DateTime(2026, 12, 16, 8),
            onNavigate: (stop, {arrivalActionLabel, onArrivalAction}) async {
              opened = stop;
              label = arrivalActionLabel;
              confirm = onArrivalAction;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Itinéraire'), findsOneWidget);
      expect(find.text('Blanchisserie Express'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('start-gps')));
      await tester.tap(find.byKey(const Key('start-gps')));
      await tester.pumpAndSettle();

      expect(opened!.kind, StopKind.residence);
      expect(label, 'Je suis arrivé au casier');
      // Leaving for the locker starts the accepted mission.
      var doc = await firestore.collection('missions').doc('m1').get();
      expect(doc.data()!['status'], 'en_route');

      await confirm!();
      doc = await firestore.collection('missions').doc('m1').get();
      expect(doc.data()!['status'], 'arrivee');
      expect(doc.data()!['arrived_at'], isNotNull);

      await tester.pumpAndSettle();
      // At the locker, the next stop is the laundry.
      expect(
        find.text('Démarrer le GPS vers Blanchisserie Express'),
        findsOneWidget,
      );
    },
  );
}
