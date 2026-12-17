import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:ttttttteee/features/delivery_drivers/data/incident_repository.dart';
import 'package:ttttttteee/features/delivery_drivers/models/incident.dart';
import 'package:ttttttteee/features/delivery_drivers/models/mission.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/incidents/my_incidents_page.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/incidents/report_incident_page.dart';

final _mission = Mission.fromMap('m1', {
  'driver_id': 'u1',
  'type': 'livraison',
  'status': 'arrivee',
  'locker_id': 'locker-A3',
  'resident_name': 'Youssef Trabelsi',
  'apartment': 'A-012',
  'time_window_start': Timestamp.fromDate(DateTime(2026, 12, 15, 11)),
  'time_window_end': Timestamp.fromDate(DateTime(2026, 12, 15, 12)),
});

void main() {
  late FakeFirebaseFirestore db;
  late List<String> uploaded;
  late File photo;

  setUp(() async {
    db = FakeFirebaseFirestore();
    uploaded = [];
    photo = File(
      '${Directory.systemTemp.path}/incident_test_${DateTime.now().microsecondsSinceEpoch}.jpg',
    )..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
  });

  tearDown(() {
    // Windows keeps the file locked while the preview image is cached.
    try {
      if (photo.existsSync()) photo.deleteSync();
    } on FileSystemException {
      // Left in the temp folder.
    }
  });

  IncidentRepository repository({bool uploadFails = false}) =>
      IncidentRepository(
        firestore: db,
        upload:
            ({
              required String driverId,
              required String incidentId,
              required File file,
            }) async {
              if (uploadFails) {
                throw FirebaseException(
                  plugin: 'storage',
                  code: 'unauthorized',
                );
              }
              final path = 'incidents/$driverId/$incidentId.jpg';
              uploaded.add(path);
              return 'https://storage.test/$path';
            },
      );

  Future<List<Map<String, dynamic>>> saved() async =>
      (await db.collection('incidents').get()).docs
          .map((d) => d.data())
          .toList();

  group('IncidentRepository', () {
    test('uploads the photo, then saves the incident', () async {
      final incident = await repository().report(
        mission: _mission,
        type: IncidentType.casierBloque,
        description: '  La porte reste bloquée.  ',
        photo: photo,
      );

      expect(uploaded, ['incidents/u1/${incident.id}.jpg']);
      final data = (await saved()).single;
      expect(data['mission_id'], 'm1');
      expect(data['driver_id'], 'u1');
      expect(data['type'], 'casier_bloque');
      expect(data['description'], 'La porte reste bloquée.');
      expect(
        data['photo_url'],
        'https://storage.test/incidents/u1/${incident.id}.jpg',
      );
      expect(data['status'], 'signale');
      expect(data['created_at'], isNotNull);
      expect(data['locker_id'], 'locker-A3');
    });

    test('by default the photo is compressed into Firestore', () async {
      final big = img.Image(width: 3000, height: 2000);
      img.fill(big, color: img.ColorRgb8(200, 120, 40));
      photo.writeAsBytesSync(img.encodeJpg(big, quality: 100));

      final repo = IncidentRepository(firestore: db);
      expect(repo.backend, IncidentPhotoBackend.firestore);
      final incident = await repo.report(
        mission: _mission,
        type: IncidentType.lingeEndommage,
        description: 'Sac déchiré.',
        photo: photo,
      );

      expect(incident.photoUrl, 'firestore:incident_photos/${incident.id}');
      final stored =
          (await db.collection('incident_photos').doc(incident.id).get())
              .data()!;
      expect(stored['driver_id'], 'u1');
      expect(stored['content_type'], 'image/jpeg');
      expect(stored['size'], lessThan(950000));
      final jpeg = img.decodeJpg((stored['data'] as Blob).bytes)!;
      expect(jpeg.width, lessThanOrEqualTo(1800));

      final image = await repo.photo(incident.photoUrl!);
      expect(image, isA<MemoryImage>());
      expect(
        await repo.photo('https://example.test/p.jpg'),
        isA<NetworkImage>(),
      );
    });

    test('photo is optional, description is not', () async {
      await repository().report(
        mission: _mission,
        type: IncidentType.residentAbsent,
        description: 'Personne à l’accueil.',
      );
      expect((await saved()).single['photo_url'], isNull);
      expect(uploaded, isEmpty);

      expect(
        () => repository().report(
          mission: _mission,
          type: IncidentType.autre,
          description: '   ',
        ),
        throwsArgumentError,
      );
    });

    test('nothing is saved when the photo upload fails', () async {
      await expectLater(
        repository(uploadFails: true).report(
          mission: _mission,
          type: IncidentType.lingeEndommage,
          description: 'Sac déchiré.',
          photo: photo,
        ),
        throwsA(
          isA<IncidentPhotoUploadException>().having(
            (e) => e.message,
            'message',
            contains('Storage'),
          ),
        ),
      );
      expect(await saved(), isEmpty);
    });

    test('lists only the driver\'s incidents, latest first', () async {
      final incidents = db.collection('incidents');
      await incidents.add({
        'driver_id': 'u1',
        'mission_id': 'm1',
        'type': 'autre',
        'description': 'old',
        'status': 'resolu',
        'created_at': Timestamp.fromDate(DateTime(2026, 12, 10)),
      });
      await incidents.add({
        'driver_id': 'u1',
        'mission_id': 'm2',
        'type': 'vehicule_panne',
        'description': 'new',
        'status': 'signale',
        'created_at': Timestamp.fromDate(DateTime(2026, 12, 15)),
      });
      await incidents.add({
        'driver_id': 'u2',
        'mission_id': 'm9',
        'type': 'autre',
        'description': 'other driver',
        'status': 'signale',
      });

      final mine = await repository().streamMyIncidents('u1').first;
      expect(mine.map((i) => i.description), ['new', 'old']);
      expect(mine.first.type, IncidentType.vehiculePanne);
      expect(mine.last.status, IncidentStatus.resolu);

      final forMission = await repository().streamForMission('m1', 'u1').first;
      expect(forMission.single.description, 'old');
    });
  });

  testWidgets('report form: type + description required, photo sent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    Incident? result;
    ImageSource? asked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<Incident>(
                MaterialPageRoute(
                  builder: (_) => ReportIncidentPage(
                    mission: _mission,
                    repository: repository(),
                    pickPhoto: (source) async {
                      asked = source;
                      return XFile(photo.path);
                    },
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    FilledButton send() => tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Envoyer le signalement'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(send().onPressed, isNull);

    await tester.tap(find.text('Casier bloqué'));
    await tester.pump();
    expect(send().onPressed, isNull); // Still no description.

    await tester.enterText(
      find.byKey(const ValueKey('incident-description')),
      'Le casier ne s’ouvre pas.',
    );
    await tester.pump();
    expect(send().onPressed, isNotNull);

    await tester.tap(find.text('Prendre une photo'));
    await tester.pumpAndSettle();
    expect(asked, ImageSource.camera);
    expect(find.byTooltip('Retirer la photo'), findsOneWidget);

    await tester.tap(find.text('Envoyer le signalement'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(result?.type, IncidentType.casierBloque);
    expect(result?.photoUrl, startsWith('https://storage.test/incidents/u1/'));
    expect((await saved()).single['description'], 'Le casier ne s’ouvre pas.');
  });

  testWidgets('Mes incidents lists the reports', (tester) async {
    await db.collection('incidents').add({
      'driver_id': 'u1',
      'mission_id': 'm1',
      'type': 'resident_absent',
      'description': 'Personne à l’accueil.',
      'status': 'signale',
      'locker_id': 'locker-A3',
      'created_at': Timestamp.fromDate(DateTime(2026, 12, 15, 11, 20)),
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MyIncidentsPage(
            uid: 'u1',
            repository: repository(),
            clock: () => DateTime(2026, 12, 15, 12),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 signalement(s) · 1 en attente'), findsOneWidget);
    expect(find.text('Résident absent'), findsOneWidget);
    expect(find.text('Aujourd’hui à 11:20 · Casier locker-A3'), findsOneWidget);

    await tester.tap(find.text('Résident absent'));
    await tester.pumpAndSettle();
    expect(find.text('Personne à l’accueil.'), findsWidgets);
  });
}
