import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:ttttttteee/features/delivery_drivers/data/ai_assistant_service.dart';
import 'package:ttttttteee/features/delivery_drivers/data/driver_document_storage.dart';
import 'package:ttttttteee/features/delivery_drivers/data/driver_onboarding_repository.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/driver_documents.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/driver_onboarding_draft.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/driver_verification.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/onboarding/widgets/document_examples_sheet.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/service_zone.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/tunisia.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/zone_change_request.dart';
import 'package:ttttttteee/features/delivery_drivers/data/driver_zone_repository.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/zone_insights.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/driver_onboarding_page.dart';
import 'package:ttttttteee/features/delivery_drivers/data/place_search_service.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/onboarding/driver_onboarding_controller.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/onboarding/zone_picker_page.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  zonePickerTests();
  tunisiaTests();
  zoneChangeTests();

  group('ServiceZone', () {
    const tunis = ServiceZone(
      label: 'Tunis',
      latitude: 36.8065,
      longitude: 10.1815,
      radiusKm: 10,
    );

    test('round-trips through its Firestore map', () {
      expect(ServiceZone.fromMap(tunis.toMap()), tunis);
      expect(tunis.toMap()['radius_km'], 10);
    });

    test('measures distances with haversine', () {
      // Tunis centre -> La Marsa is about 15 km.
      final km = ServiceZone.distanceKm(36.8065, 10.1815, 36.8782, 10.3247);
      expect(km, closeTo(15, 3));
      expect(tunis.contains(36.8100, 10.1900), isTrue);
      expect(tunis.contains(36.8782, 10.3247), isFalse);
    });
  });

  group('VehicleCompliance', () {
    final today = DateTime(2026, 12, 15);
    final validVan = VehicleDetails(
      plate: '245 tu 1234',
      licenceCategory: LicenceCategory.b,
      licenceExpiry: DateTime(2030),
      insuranceExpiry: DateTime(2027, 6),
      inspectionExpiry: DateTime(2027, 6),
      ptacKg: 2000,
      emptyWeightKg: 1400,
    );

    ComplianceReport check(
      VehicleType vehicle,
      double capacity,
      VehicleDetails details,
    ) => VehicleCompliance.evaluate(
      vehicle: vehicle,
      capacityKg: capacity,
      details: details,
      today: today,
    );

    test('refuses a load above the carte grise payload', () {
      // 2000 - 1400 - 75 (driver) = 525 kg allowed.
      final report = check(VehicleType.van, 800, validVan);
      expect(report.payloadKg, 525);
      expect(report.maxCapacityKg, 525);
      expect(report.ok, isFalse);
      expect(report.forField('capacity').single.blocking, isTrue);

      expect(check(VehicleType.van, 500, validVan).ok, isTrue);
    });

    test('accepts 800 kg when the carte grise allows it', () {
      final report = check(
        VehicleType.van,
        800,
        validVan.copyWith(ptacKg: 2600, emptyWeightKg: 1500),
      );
      expect(report.payloadKg, 1025);
      expect(report.maxCapacityKg, 1025); // carte grise payload, no type cap
      expect(report.ok, isTrue);
    });

    test('rejects impossible weights', () {
      final report = check(
        VehicleType.van,
        400,
        validVan.copyWith(ptacKg: 1200, emptyWeightKg: 1400),
      );
      expect(report.forField('ptac'), isNotEmpty);
      expect(report.ok, isFalse);
    });

    test('checks the licence category against the vehicle', () {
      final motoLicence = validVan.copyWith(licenceCategory: LicenceCategory.a);
      expect(check(VehicleType.van, 400, motoLicence).ok, isFalse);

      // Over 3.5 t a category B licence is no longer enough.
      final heavy = validVan.copyWith(ptacKg: 4200, emptyWeightKg: 2500);
      expect(
        check(VehicleType.van, 400, heavy).forField('licence_category'),
        isNotEmpty,
      );
      expect(
        check(
          VehicleType.van,
          400,
          heavy.copyWith(licenceCategory: LicenceCategory.c1),
        ).ok,
        isTrue,
      );
    });

    test('blocks expired papers and warns before expiry', () {
      final expired = validVan.copyWith(insuranceExpiry: DateTime(2026, 12, 1));
      expect(check(VehicleType.van, 400, expired).ok, isFalse);

      final soon = validVan.copyWith(insuranceExpiry: DateTime(2026, 12, 30));
      final report = check(VehicleType.van, 400, soon);
      expect(report.ok, isTrue);
      expect(report.forField('insurance_expiry').single.blocking, isFalse);
    });

    test('a bike needs no vehicle papers', () {
      final report = check(VehicleType.bike, 20, const VehicleDetails());
      expect(report.ok, isTrue);
      expect(DocumentKind.requiredFor(VehicleType.bike), [
        DocumentKind.idCard,
        DocumentKind.selfie,
      ]);
    });
  });

  group('DriverOnboardingController', () {
    DriverOnboardingController controller() =>
        DriverOnboardingController(clock: () => DateTime(2026, 12, 15));

    Future<void> addAllPhotos(DriverOnboardingController c) async {
      for (final (kind, side) in c.draft.requiredPhotos) {
        await c.addPhoto(kind, side, '/tmp/${kind.id}_${side.id}.jpg');
      }
    }

    test('needs a vehicle, valid documents, then a zone', () async {
      final c = controller();
      await c.load();
      expect(c.step, 0);
      expect(c.canContinue, isFalse);

      c.selectVehicle(VehicleType.van);
      expect(c.draft.capacityKg, VehicleType.van.defaultCapacityKg);
      c.next();
      expect(c.step, DriverOnboardingController.documentsStep);
      expect(c.canContinue, isFalse);
      expect(c.blockingHint, '9 photo(s) à ajouter');

      await addAllPhotos(c);
      expect(c.documentsComplete, isTrue);
      expect(c.canContinue, isFalse); // papers not filled in yet

      c.setDetails(
        VehicleDetails(
          plate: '245 TU 1234',
          licenceCategory: LicenceCategory.b,
          licenceExpiry: DateTime(2030),
          insuranceExpiry: DateTime(2027, 6),
          inspectionExpiry: DateTime(2027, 6),
          ptacKg: 2000,
          emptyWeightKg: 1600,
        ),
      );
      // 2000 - 1600 - 75 = 325 kg, below the declared 400 kg.
      expect(c.canContinue, isFalse);
      c.applyMaxCapacity();
      expect(c.draft.capacityKg, 325);
      // The AI pre-check of the carte grise is required for a van.
      expect(c.canContinue, isFalse);
      expect(c.blockingHint, contains('pré-vérification'));

      final dir = Directory.systemTemp.createTempSync('cg');
      addTearDown(() => dir.deleteSync(recursive: true));
      for (final side in DocumentKind.registration.sides) {
        final file = File('${dir.path}/${side.id}.jpg')
          ..writeAsBytesSync(img.encodeJpg(img.Image(width: 20, height: 20)));
        await c.addPhoto(DocumentKind.registration, side, file.path);
      }
      await c.runPrecheck(
        AiAssistantService(
          config: () async =>
              const AiConfig(url: 'https://demo.trycloudflare.com', key: 'k'),
          client: MockClient(
            (_) async => http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'ok': true,
                  'result': {
                    'verdict': 'conforme',
                    'summary': 'OK',
                    'checks': <Object>[],
                  },
                }),
              ),
              200,
            ),
          ),
        ),
      );
      expect(c.canContinue, isTrue);

      c.next();
      expect(c.step, 2);
      expect(c.canContinue, isFalse);
      // Location first, then a zone in Tunisia.
      c.setZone(ServiceZone.fallback);
      expect(c.canContinue, isFalse);
      expect(c.blockingHint, contains('localisation'));
      c.setLocationReady(true);
      c.setZone(
        ServiceZone.fallback.copyWith(latitude: 36.75, longitude: 3.06),
      ); // Algiers
      expect(c.canContinue, isFalse);
      c.setZone(ServiceZone.fallback);
      expect(c.canContinue, isTrue);
      c.next();
      expect(c.step, 3);
    });

    test('restores the saved draft after a restart', () async {
      final first = controller();
      await first.load();
      first.selectVehicle(VehicleType.bike);
      first.setCapacity(20);
      first.next();
      await addAllPhotos(first);
      first.next();
      first.setZone(ServiceZone.fallback.copyWith(radiusKm: 5));
      await Future<void>.delayed(Duration.zero);

      final second = controller();
      await second.load();
      expect(second.step, 2);
      expect(second.draft.vehicle, VehicleType.bike);
      expect(second.draft.capacityKg, 20);
      expect(second.draft.zone?.radiusKm, 5);
      expect(second.documentsComplete, isTrue);
    });
  });

  test('a rejected application only asks again for refused photos', () {
    final sent = DriverOnboardingDraft(
      step: 3,
      vehicle: VehicleType.bike,
      capacityKg: 20,
      zone: ServiceZone.fallback,
      photos: {
        for (final (kind, side) in const DriverOnboardingDraft(
          vehicle: VehicleType.bike,
        ).requiredPhotos)
          documentKey(kind, side): DocumentPhoto(
            kind: kind,
            side: side,
            storagePath: 'driver_documents/u/${documentKey(kind, side)}.jpg',
          ),
      },
    );
    final verification = DriverVerification.fromDriverDoc({
      'verification': {
        'status': 'rejected',
        'rejections': {'selfie_single': 'Photo floue ou illisible'},
        'submission': sent.toJson(),
      },
    });

    final draft = const DriverOnboardingRepository().draftForResubmission(
      verification,
    );
    expect(draft.step, DriverOnboardingController.documentsStep);
    expect(draft.photo(DocumentKind.selfie, DocumentSide.single), isNull);
    expect(draft.photo(DocumentKind.idCard, DocumentSide.front), isNotNull);
    expect(draft.zone, ServiceZone.fallback);
  });

  test('photos are compressed to fit in a Firestore document', () {
    // A noisy 4000x3000 photo, much bigger than 1 MiB once encoded.
    final photo = img.Image(width: 4000, height: 3000);
    var seed = 7;
    for (final pixel in photo) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      pixel
        ..r = seed & 0xff
        ..g = (seed >> 8) & 0xff
        ..b = (seed >> 16) & 0xff;
    }
    final original = img.encodePng(photo);
    expect(
      original.length,
      greaterThan(DriverDocumentStorage.maxFirestoreBytes),
    );

    final jpeg = DriverDocumentStorage.compressForFirestore(original);
    expect(
      jpeg.length,
      lessThanOrEqualTo(DriverDocumentStorage.maxFirestoreBytes),
    );
    final decoded = img.decodeJpg(jpeg)!;
    expect(decoded.width, lessThanOrEqualTo(1800));
    expect(decoded.width / decoded.height, closeTo(4 / 3, 0.01));
  });

  test('drivers activated before document checks stay approved', () {
    expect(
      DriverVerification.fromDriverDoc({'onboarding_completed': true}).status,
      VerificationStatus.approved,
    );
    expect(
      DriverVerification.fromDriverDoc(null).status,
      VerificationStatus.none,
    );
  });

  testWidgets('onboarding goes from vehicle to the documents step', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625; // a common Android phone
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: DriverOnboardingPage(userName: 'Omar')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Votre véhicule'), findsOneWidget);
    expect(find.text('Choisissez un véhicule pour continuer'), findsOneWidget);

    await tester.tap(find.text('Voiture'));
    await tester.pumpAndSettle();
    expect(find.text('Capacité de chargement'), findsOneWidget);

    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    expect(find.text('Étape 2 sur 4'), findsOneWidget);
    expect(find.text('Vos documents'), findsOneWidget);
    expect(find.text('8 photo(s) à ajouter'), findsOneWidget);

    // A car needs the licence, carte grise and insurance, not the van's
    // technical inspection.
    expect(find.text('Carte grise', skipOffstage: false), findsOneWidget);
    expect(find.text('Visite technique', skipOffstage: false), findsNothing);

    await tester.tap(find.byTooltip('Étape précédente'));
    await tester.pumpAndSettle();
    expect(find.text('Étape 1 sur 4'), findsOneWidget);
  });

  testWidgets('the examples sheet shows good and bad photos', (tester) async {
    ImageSource? source;
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => source = await DocumentExamplesSheet.show(
              context,
              subtitle: 'Permis de conduire · Recto',
              withActions: true,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (final label in [
      'Correct',
      'Photocopie',
      'Floue',
      'Reflet',
      'Incomplète',
      'Trop petite',
    ]) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.tap(find.text('Prendre une photo'));
    await tester.pumpAndSettle();
    expect(source, ImageSource.camera);
  });
}

class _FakeSearch extends PlaceSearchService {
  @override
  Future<List<PlaceSuggestion>> search(String query) async => const [
    PlaceSuggestion(
      title: 'La Marsa',
      subtitle: 'Tunis, Tunisie',
      latitude: 36.8782,
      longitude: 10.3247,
    ),
  ];

  @override
  Future<PlaceDetails?> reverse(double latitude, double longitude) async =>
      const PlaceDetails(
        label: 'La Marsa, Tunis',
        delegation: 'La Marsa',
        governorate: 'Tunis',
        countryCode: 'tn',
      );
}

void tunisiaTests() {
  group('Tunisia', () {
    test('contains Tunisian cities and islands only', () {
      expect(Tunisia.contains(36.8065, 10.1815), isTrue); // Tunis
      expect(Tunisia.contains(33.8869, 10.0982), isTrue); // Gabès
      expect(Tunisia.contains(33.8076, 10.8451), isTrue); // Djerba
      expect(Tunisia.contains(32.93, 10.45), isTrue); // Tataouine
      expect(Tunisia.contains(36.7538, 3.0588), isFalse); // Algiers
      expect(Tunisia.contains(32.8872, 13.1913), isFalse); // Tripoli
      expect(Tunisia.contains(37.5, 14.0), isFalse); // Sicily
      expect(Tunisia.governorates, hasLength(24));
      for (final g in Tunisia.governorates) {
        expect(
          Tunisia.contains(g.latitude, g.longitude),
          isTrue,
          reason: g.name,
        );
      }
    });

    test('cleans administrative names', () {
      expect(
        PlaceSearchService.cleanAdminName('Gouvernorat de Tunis'),
        'Tunis',
      );
      expect(
        PlaceSearchService.cleanAdminName('Délégation La Marsa'),
        'La Marsa',
      );
      expect(
        PlaceSearchService.cleanAdminName('Gouvernorat de l’Ariana'),
        'Ariana',
      );
      expect(PlaceSearchService.cleanAdminName('Sfax'), 'Sfax');
      expect(PlaceSearchService.cleanAdminName(''), isNull);
    });

    test('zone insights advise a radius for the vehicle', () {
      expect(
        ZoneInsights.crossingTime(VehicleType.motorbike, 10).inMinutes,
        56,
      );
      expect(ZoneInsights.radiusAdvice(VehicleType.bike, 10), isNotNull);
      expect(ZoneInsights.radiusAdvice(VehicleType.car, 10), isNull);
      expect(
        ZoneInsights.formatDuration(const Duration(minutes: 75)),
        '1 h 15',
      );
    });
  });
}

void zonePickerTests() {
  testWidgets('zone picker searches, sets a radius and returns the zone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    ServiceZone? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<ServiceZone>(
                MaterialPageRoute(
                  builder: (_) => ZonePickerPage(searchService: _FakeSearch()),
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

    await tester.enterText(find.byType(TextField), 'Marsa');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('La Marsa').last);
    await tester.pumpAndSettle();

    // No more fixed chips: a continuous slider sets the distance.
    expect(find.text('Gouvernorats'), findsNothing);
    expect(find.byType(Slider), findsOneWidget);
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(5.2);
    slider.onChangeEnd!(5.2);
    await tester.pumpAndSettle();
    expect(find.text('5 km'), findsOneWidget);
    expect(find.text('La Marsa · Gouvernorat de Tunis'), findsOneWidget);

    await tester.tap(find.text('Appliquer'));
    await tester.pumpAndSettle();
    expect(result?.label, 'La Marsa');
    expect(result?.radiusKm, 5);
    expect(result?.latitude, 36.8782);
    expect(result?.governorate, 'Tunis');
    expect(result?.delegation, 'La Marsa');
  });
}

void zoneChangeTests() {
  test('a zone change keeps the approved zone until review', () {
    final requested = ServiceZone.fallback.copyWith(
      label: 'Sfax',
      latitude: 34.74,
      longitude: 10.76,
      radiusKm: 8,
      governorate: 'Sfax',
    );
    final state = DriverZoneState.fromDriverDoc({
      'vehicle_type': VehicleType.motorbike.id,
      'service_zone': ServiceZone.fallback.toMap(),
      'zone_change_request': {
        'zone': requested.toMap(),
        'status': 'pending',
        'requested_at': DateTime(2026, 12, 15),
      },
    });
    expect(state.zone, ServiceZone.fallback);
    expect(state.vehicle, VehicleType.motorbike);
    expect(state.request?.pending, isTrue);
    expect(state.request?.zone, requested);
    expect(state.request?.requestedAt, DateTime(2026, 12, 15));

    final refused = ZoneChangeRequest.fromMap({
      'zone': requested.toMap(),
      'status': 'rejected',
      'reason': 'Zone déjà couverte',
    });
    expect(refused?.status, ZoneChangeStatus.rejected);
    expect(refused?.reason, 'Zone déjà couverte');
    expect(ZoneChangeRequest.fromMap({'status': 'pending'}), isNull);
  });
}
