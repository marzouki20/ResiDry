import 'dart:convert';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:ttttttteee/features/delivery_drivers/data/ai_assistant_service.dart';
import 'package:ttttttteee/features/delivery_drivers/data/incident_repository.dart';
import 'package:ttttttteee/features/delivery_drivers/models/incident.dart';
import 'package:ttttttteee/features/delivery_drivers/models/mission.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/incidents/report_incident_page.dart';

const config = AiConfig(url: 'https://demo.trycloudflare.com/', key: 'k-123');

final mission = Mission(
  id: 'm1',
  driverId: 'u1',
  type: MissionType.collecte,
  status: MissionStatus.arrivee,
  lockerId: 'locker-A1',
  residenceId: 'res-1',
  residentName: 'Sarra Ben Ali',
  apartment: 'B-204',
  timeWindowStart: DateTime(2026, 12, 16, 9),
  timeWindowEnd: DateTime(2026, 12, 16, 10),
  createdAt: DateTime(2026, 12, 16, 7),
);

Map<String, dynamic> advice({bool photoMatches = true}) => {
  'ok': true,
  'task': 'incident',
  'result': {
    'type': 'casier_bloque',
    'description': 'Le casier ne s’ouvre pas malgré trois essais.',
    'severity': 'haute',
    'actions': ['Contacter le support', 'Essayer un autre casier'],
    'photo_summary': photoMatches ? 'Un casier fermé' : 'Une carte grise',
    'photo_matches': photoMatches,
    'confidence': 0.9,
  },
};

void main() {
  group('AI service', () {
    test('sends only what the AI needs, with the key', () async {
      late http.Request sent;
      final service = AiAssistantService(
        config: () async => config,
        client: MockClient((request) async {
          sent = request;
          return http.Response.bytes(utf8.encode(jsonEncode(advice())), 200);
        }),
      );
      final result = await service.analyzeIncident(
        description: 'casier souvre pas',
        missionType: MissionType.collecte,
        hint: IncidentType.autre,
      );

      expect(
        sent.url.toString(),
        'https://demo.trycloudflare.com/webhook/residry-ai',
      );
      expect(sent.headers['X-ResiDry-Key'], 'k-123');
      final body = jsonDecode(sent.body) as Map<String, dynamic>;
      expect(body['task'], 'incident');
      expect(body['type_hint'], 'autre');
      expect(body['has_photo'], isFalse);
      expect(body.containsKey('photo_base64'), isFalse);
      // No personal data.
      expect(sent.body.contains('Sarra'), isFalse);

      expect(result.type, IncidentType.casierBloque);
      expect(result.severity, 'haute');
      expect(result.actions, hasLength(2));
      expect(result.toMap(applied: true)['applied'], isTrue);
    });

    test('explains each failure', () async {
      Future<String> failure(
        AiConfig c,
        Future<http.Response> Function(http.Request) handler,
      ) async {
        try {
          await AiAssistantService(
            config: () async => c,
            client: MockClient(handler),
          ).ping();
          return 'no error';
        } on AiUnavailableException catch (error) {
          return error.message;
        }
      }

      expect(
        await failure(
          const AiConfig(url: '', key: ''),
          (_) async => http.Response('', 200),
        ),
        contains('IA non configurée'),
      );
      expect(
        await failure(config, (_) async => http.Response('{}', 401)),
        'Clé du serveur IA refusée.',
      );
      expect(
        await failure(config, (_) async => http.Response('Cannot POST', 404)),
        contains('Workflow IA introuvable'),
      );
      expect(
        await failure(
          config,
          (_) async => http.Response('{"ok":false,"error":"quota"}', 200),
        ),
        contains('quota'),
      );
      expect(
        await failure(config, (_) async => throw const SocketException('x')),
        contains('injoignable'),
      );
    });

    test('photos are reduced before leaving the phone', () {
      final big = img.Image(width: 3000, height: 2000);
      final small = img.decodeJpg(
        shrinkForAi(img.encodeJpg(big, quality: 95)),
      )!;
      expect(small.width, 1024);
      expect(small.height, lessThan(700));
    });
  });

  testWidgets('the AI suggests, the driver applies, the analysis is saved', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final firestore = FakeFirebaseFirestore();
    await firestore.collection('missions').doc('m1').set(mission.toMap());
    final repository = IncidentRepository(
      firestore: firestore,
      upload: ({required driverId, required incidentId, required file}) async =>
          'firestore:incident_photos/$incidentId',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReportIncidentPage(
          mission: mission,
          repository: repository,
          ai: AiAssistantService(
            config: () async => config,
            client: MockClient(
              (_) async =>
                  http.Response.bytes(utf8.encode(jsonEncode(advice())), 200),
            ),
          ),
        ),
      ),
    );

    OutlinedButton aiButton() => tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('incident-ai')),
    );
    expect(aiButton().onPressed, isNull); // Needs a few words first.

    await tester.tap(find.text('Autre'));
    await tester.enterText(
      find.byKey(const ValueKey('incident-description')),
      'casier souvre pas jai essaye 3 fois',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('incident-ai')));
    await tester.pumpAndSettle();

    expect(find.text('Analyse IA'), findsOneWidget);
    expect(find.text('Gravité : haute'), findsOneWidget);
    expect(find.text('Contacter le support'), findsOneWidget);

    await tester.ensureVisible(
      find.text('Appliquer le type et la description'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appliquer le type et la description'));
    await tester.pumpAndSettle();
    expect(find.text('Suggestions appliquées'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('incident-description')))
          .controller!
          .text,
      'Le casier ne s’ouvre pas malgré trois essais.',
    );

    await tester.tap(find.text('Envoyer le signalement'));
    await tester.pumpAndSettle();

    final saved = (await firestore.collection('incidents').get()).docs.single;
    expect(saved['type'], 'casier_bloque');
    expect(
      saved['description'],
      'Le casier ne s’ouvre pas malgré trois essais.',
    );
    final ai = saved['ai'] as Map;
    expect(ai['severity'], 'haute');
    expect(ai['applied'], isTrue);
    expect(ai['suggested_type'], 'casier_bloque');
  });

  testWidgets('without the AI server, the report still works', (tester) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: ReportIncidentPage(
          mission: mission,
          repository: IncidentRepository(firestore: FakeFirebaseFirestore()),
          ai: AiAssistantService(
            config: () async => config,
            client: MockClient((_) async => throw const SocketException('x')),
          ),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('incident-description')),
      'résident absent',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('incident-ai')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Serveur IA injoignable'), findsOneWidget);
    expect(
      find.textContaining('Vous pouvez envoyer le signalement sans l’IA'),
      findsOneWidget,
    );
  });
}
