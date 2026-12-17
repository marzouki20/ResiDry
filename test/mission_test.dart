import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ttttttteee/features/delivery_drivers/data/mission_repository.dart';
import 'package:ttttttteee/features/delivery_drivers/models/mission.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/missions/mission_detail_page.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/missions/missions_list_page.dart';

void main() {
  final day = DateTime(2026, 12, 15);

  group('Mission model', () {
    test('reads and writes snake_case Firestore fields', () {
      final mission = Mission.fromMap('m1', {
        'driver_id': 'u1',
        'type': 'livraison',
        'status': 'en_route',
        'locker_id': 'locker-A1',
        'residence_id': 'res-1',
        'resident_name': 'Sarra',
        'apartment': 'B-204',
        'time_window_start': Timestamp.fromDate(DateTime(2026, 12, 15, 9)),
        'time_window_end': Timestamp.fromDate(DateTime(2026, 12, 15, 10)),
        'priority': 'urgente',
        'created_at': Timestamp.fromDate(DateTime(2026, 12, 14)),
        'started_at': Timestamp.fromDate(DateTime(2026, 12, 15, 9, 5)),
        'completed_at': null,
      });
      expect(mission.type, MissionType.livraison);
      expect(mission.status, MissionStatus.enRoute);
      expect(mission.priority, MissionPriority.urgente);
      expect(mission.timeWindowStart, DateTime(2026, 12, 15, 9));
      expect(mission.startedAt, DateTime(2026, 12, 15, 9, 5));
      expect(mission.completedAt, isNull);

      final map = mission.toMap();
      expect(map['status'], 'en_route');
      expect(map['driver_id'], 'u1');
      expect(map['locker_id'], 'locker-A1');
      expect(map['time_window_end'], isA<Timestamp>());
      expect(map.containsKey('is_test'), isFalse);
    });

    test('unknown values fall back to safe defaults', () {
      final mission = Mission.fromMap('m2', {'status': '???', 'type': 1});
      expect(mission.status, MissionStatus.assignee);
      expect(mission.type, MissionType.collecte);
      expect(mission.priority, MissionPriority.normale);
    });

    test('status moves forward one step at a time', () {
      expect(MissionStatus.assignee.canMoveTo(MissionStatus.acceptee), isTrue);
      expect(MissionStatus.acceptee.canMoveTo(MissionStatus.enRoute), isTrue);
      expect(MissionStatus.assignee.canMoveTo(MissionStatus.terminee), isFalse);
      expect(MissionStatus.arrivee.canMoveTo(MissionStatus.enRoute), isFalse);
      expect(MissionStatus.enRoute.canMoveTo(MissionStatus.annulee), isTrue);
      expect(MissionStatus.terminee.canMoveTo(MissionStatus.annulee), isFalse);
      expect(MissionStatus.annulee.canMoveTo(MissionStatus.acceptee), isFalse);
    });
  });

  group('MissionRepository', () {
    late FakeFirebaseFirestore db;
    late MissionRepository repository;

    setUp(() {
      db = FakeFirebaseFirestore();
      repository = MissionRepository(firestore: db);
    });

    test(
      'creates 4 test missions and streams only the driver\'s day',
      () async {
        await repository.createTestMissions('u1', now: day);
        await repository.createTestMissions('u2', now: day);
        await repository.createTestMissions(
          'u1',
          now: day.add(const Duration(days: 1)),
        );

        final missions = await repository
            .streamMissionsForDriver('u1', day)
            .first;
        expect(missions, hasLength(4));
        expect(missions.every((m) => m.driverId == 'u1'), isTrue);
        expect(missions.every((m) => m.isTest), isTrue);
        expect(
          missions.map((m) => m.timeWindowStart.hour),
          orderedEquals([9, 11, 14, 17]),
        );
        expect(
          missions.every((m) => m.status == MissionStatus.assignee),
          isTrue,
        );
      },
    );

    test('updateStatus follows the life cycle and stamps times', () async {
      await repository.createTestMissions('u1', now: day);
      final id =
          (await repository.streamMissionsForDriver('u1', day).first).first.id;

      Future<Mission> read() async =>
          Mission.fromFirestore(await db.collection('missions').doc(id).get());

      await repository.updateStatus(id, MissionStatus.acceptee);
      expect((await read()).acceptedAt, isNotNull);
      await repository.updateStatus(id, MissionStatus.enRoute);
      expect((await read()).startedAt, isNotNull);

      await expectLater(
        repository.updateStatus(id, MissionStatus.terminee),
        throwsA(isA<InvalidMissionTransition>()),
      );

      await repository.updateStatus(id, MissionStatus.arrivee);
      expect((await read()).arrivedAt, isNotNull);
      await repository.updateStatus(id, MissionStatus.terminee);
      final done = await read();
      expect(done.status, MissionStatus.terminee);
      expect(done.completedAt, isNotNull);

      await expectLater(
        repository.updateStatus(
          id,
          MissionStatus.annulee,
          cancelReason: 'Résident absent',
        ),
        throwsA(isA<InvalidMissionTransition>()),
      );
    });
  });

  test('cancelling needs a reason and records it', () async {
    final db = FakeFirebaseFirestore();
    final repository = MissionRepository(firestore: db);
    await repository.createTestMissions('u1', now: day);
    final id =
        (await repository.streamMissionsForDriver('u1', day).first).first.id;

    expect(
      () => repository.updateStatus(id, MissionStatus.annulee),
      throwsArgumentError,
    );
    expect(
      () => repository.updateStatus(
        id,
        MissionStatus.annulee,
        cancelReason: '   ',
      ),
      throwsArgumentError,
    );

    await repository.updateStatus(
      id,
      MissionStatus.annulee,
      cancelReason: 'Casier en panne',
    );
    final mission = Mission.fromFirestore(
      await db.collection('missions').doc(id).get(),
    );
    expect(mission.status, MissionStatus.annulee);
    expect(mission.cancelReason, 'Casier en panne');
    expect(mission.cancelledAt, isNotNull);
  });

  test('tabs split today, upcoming and finished missions', () {
    final now = DateTime(2026, 12, 15, 12);
    Mission at(String id, DateTime start, MissionStatus status) =>
        Mission.fromMap(id, {
          'status': status.id,
          'time_window_start': Timestamp.fromDate(start),
          'time_window_end': Timestamp.fromDate(
            start.add(const Duration(hours: 1)),
          ),
        });
    final missions = [
      at('late', DateTime(2026, 12, 14, 9), MissionStatus.acceptee),
      at('today', DateTime(2026, 12, 15, 16), MissionStatus.assignee),
      at('active', DateTime(2026, 12, 15, 18), MissionStatus.enRoute),
      at('tomorrow', DateTime(2026, 12, 16, 9), MissionStatus.assignee),
      at('done', DateTime(2026, 12, 15, 9), MissionStatus.terminee),
      at('cancelled', DateTime(2026, 12, 13, 9), MissionStatus.annulee),
    ];
    List<String> ids(MissionTab tab) =>
        tab.select(missions, now).map((m) => m.id).toList();

    // In progress first, then by time; yesterday's late mission stays.
    expect(ids(MissionTab.today), ['active', 'late', 'today']);
    expect(ids(MissionTab.upcoming), ['tomorrow']);
    expect(ids(MissionTab.done), ['done', 'cancelled']);
  });

  testWidgets('list → detail: Accepter, Démarrer, arrivé, Terminer, Annuler', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final db = FakeFirebaseFirestore();
    final repository = MissionRepository(firestore: db);
    await repository.createTestMissions('u1', now: day);
    await repository.createTestMissions(
      'u1',
      now: day.add(const Duration(days: 2)),
    );
    String? opened;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MissionsListPage(
            uid: 'u1',
            repository: repository,
            onOpenLocker: (locker) => opened = locker,
            clock: () => DateTime(2026, 12, 15, 8),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Aujourd’hui (4)'), findsOneWidget);
    expect(find.text('À venir (4)'), findsOneWidget);

    // Open the 9:00 collect and go through every step.
    await tester.tap(find.text('Collecte · Sarra Ben Ali'));
    await tester.pumpAndSettle();
    expect(find.text('B-204'), findsOneWidget);
    expect(find.text('locker-A1'), findsOneWidget);
    expect(find.text('Aujourd’hui, 09:00 – 10:00'), findsOneWidget);

    for (final label in ['Accepter', 'Démarrer', 'Je suis arrivé']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(
      find.text('Ouvrir le casier locker-A1'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(MissionDetailPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ouvrir le casier locker-A1'));
    expect(opened, 'locker-A1');

    await tester.tap(find.text('Terminer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmer'));
    await tester.pumpAndSettle();
    expect(find.text('Terminer'), findsNothing); // No more actions.

    final done = (await repository.streamMissionsForDriver('u1', day).first)
        .firstWhere((m) => m.residentName == 'Sarra Ben Ali');
    expect(done.status, MissionStatus.terminee);
    for (final time in [
      done.acceptedAt,
      done.startedAt,
      done.arrivedAt,
      done.completedAt,
    ]) {
      expect(time, isNotNull);
    }

    // Back to the list: it moved to « Terminées ».
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Aujourd’hui (3)'), findsOneWidget);

    // Cancel another one: the reason is mandatory.
    await tester.tap(find.text('Livraison · Youssef Trabelsi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Confirmer l’annulation');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(find.text('Résident absent'));
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Motif d’annulation : Résident absent'), findsOneWidget);
  });

  testWidgets('detail shows a missing mission', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MissionDetailPage(
          missionId: 'nope',
          repository: MissionRepository(firestore: FakeFirebaseFirestore()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cette mission n’existe plus.'), findsOneWidget);
  });
}
