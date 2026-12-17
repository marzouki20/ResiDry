import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttttttteee/features/auth/domain/tunisian_phone.dart';
import 'package:ttttttteee/features/auth/presentation/pages/sign_up_page.dart';
import 'package:ttttttteee/features/delivery_drivers/data/ai_assistant_service.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/driver_documents.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/driver_onboarding_draft.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/registration_precheck.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/onboarding/driver_onboarding_controller.dart';

const config = AiConfig(url: 'https://demo.trycloudflare.com', key: 'k-123');

final van = VehicleDetails(
  plate: '245 TU 1234',
  licenceCategory: LicenceCategory.b,
  licenceExpiry: DateTime(2030),
  insuranceExpiry: DateTime(2027, 6),
  inspectionExpiry: DateTime(2027, 6),
  ptacKg: 2600,
  emptyWeightKg: 1400,
);

Map<String, dynamic> precheckAnswer() => {
  'ok': true,
  'task': 'documents',
  'result': {
    'verdict': 'incoherent',
    'summary': 'Des valeurs saisies ne correspondent pas à la carte grise.',
    'is_registration': true,
    'readable': true,
    'quality_issues': ['reflet'],
    'read': {
      'plate': '245 TU 1234',
      'ptac_kg': 2000,
      'empty_weight_kg': 1400,
      'payload_kg': 525,
      'vehicle_category': 'camionnette',
    },
    'checks': [
      {
        'field': 'plate',
        'label': 'Immatriculation',
        'status': 'ok',
        'message': 'Immatriculation conforme.',
      },
      {
        'field': 'ptac',
        'label': 'PTAC',
        'declared': 2600,
        'read': 2000,
        'status': 'different',
        'message': 'PTAC saisi 2600 kg, lu 2000 kg.',
      },
      {
        'field': 'capacity',
        'label': 'Charge',
        'declared': 800,
        'read': 525,
        'status': 'different',
        'message': 'Charge déclarée 800 kg > 525 kg autorisés.',
      },
    ],
    'notes': '',
    'confidence': 0.86,
  },
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Tunisian phone', () {
    test('accepts mobile numbers in any common form', () {
      for (final input in [
        '22 123 456',
        '+216 98 765 432',
        '0021655111222',
        '216 41 000 000',
      ]) {
        expect(TunisianPhone.validate(input), isNull, reason: input);
      }
      expect(TunisianPhone.toE164('+216 98 765 432'), '+21698765432');
      expect(TunisianPhone.formatNational('98765432'), '98 765 432');
    });

    test('refuses fixed lines, short numbers and empty input', () {
      expect(TunisianPhone.validate(''), contains('obligatoire'));
      expect(TunisianPhone.validate('22 123 45'), contains('8 chiffres'));
      expect(TunisianPhone.validate('71 123 456'), contains('mobile'));
    });

    test('the input formatter keeps 8 digits with spaces', () {
      const f = TunisianPhoneInputFormatter();
      final value = f.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: '9876543210'),
      );
      expect(value.text, '98 765 432');
    });

    testWidgets('the phone field only appears for the Livreur role', (
      tester,
    ) async {
      Future<void> pump(String role) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SignUpPage(
                passwordVisible: false,
                acceptedTerms: true,
                onTogglePassword: () {},
                onToggleTerms: (_) {},
                nameController: TextEditingController(),
                emailController: TextEditingController(),
                passwordController: TextEditingController(),
                phoneController: TextEditingController(),
                selectedRole: role,
                onRoleChanged: (_) {},
                onSignUp: () {},
                onGoogleSignIn: () {},
                isSubmitting: false,
              ),
            ),
          ),
        ),
      );

      await pump('Résident');
      expect(find.byKey(const ValueKey('sign-up-phone')), findsNothing);

      await pump('Livreur');
      expect(find.byKey(const ValueKey('sign-up-phone')), findsOneWidget);
      expect(find.text('+216 '), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('sign-up-phone')),
        '98765432123',
      );
      expect(find.text('98 765 432'), findsOneWidget);
    });
  });

  group('Free capacity for car and van', () {
    test('the maximum is the carte grise payload, not a fixed limit', () {
      // 3000 - 1200 - 75 = 1725 kg, above the old 250 kg car limit.
      final report = VehicleCompliance.evaluate(
        vehicle: VehicleType.car,
        capacityKg: 1500,
        details: van.copyWith(ptacKg: 3000, emptyWeightKg: 1200),
        today: DateTime(2026, 12, 16),
      );
      expect(report.payloadKg, 1725);
      expect(report.maxCapacityKg, 1725);
      expect(report.forField('capacity'), isEmpty);
    });

    test('a load under the logical minimum is refused', () {
      final report = VehicleCompliance.evaluate(
        vehicle: VehicleType.van,
        capacityKg: 40,
        details: van,
        today: DateTime(2026, 12, 16),
      );
      expect(report.forField('capacity').single.message, contains('100 kg'));
      expect(VehicleType.van.capacityError(40), contains('Minimum 100 kg'));
      expect(VehicleType.car.capacityError(300), isNull);
    });

    test('the vehicle step waits for a valid capacity', () async {
      final c = DriverOnboardingController(clock: () => DateTime(2026, 12, 16));
      await c.load();
      c.selectVehicle(VehicleType.van);
      c.setCapacity(50);
      expect(c.canContinue, isFalse);
      expect(c.blockingHint, contains('Minimum 100 kg'));
      c.setCapacity(1200);
      expect(c.canContinue, isTrue);
    });
  });

  group('AI pre-check of the carte grise', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('precheck'));
    tearDown(() => dir.deleteSync(recursive: true));

    String photo(String name) {
      final file = File('${dir.path}/$name.jpg')
        ..writeAsBytesSync(img.encodeJpg(img.Image(width: 40, height: 30)));
      return file.path;
    }

    test('sends only the carte grise and the typed values', () async {
      late Map<String, dynamic> sent;
      final ai = AiAssistantService(
        config: () async => config,
        client: MockClient((request) async {
          sent = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response.bytes(
            utf8.encode(jsonEncode(precheckAnswer())),
            200,
          );
        }),
      );

      final c = DriverOnboardingController(clock: () => DateTime(2026, 12, 16));
      await c.load();
      c.selectVehicle(VehicleType.van);
      c.setCapacity(800);
      c.setDetails(van);
      await c.addPhoto(
        DocumentKind.registration,
        DocumentSide.front,
        photo('front'),
      );
      await c.addPhoto(
        DocumentKind.registration,
        DocumentSide.back,
        photo('back'),
      );
      await c.addPhoto(DocumentKind.idCard, DocumentSide.front, photo('cin'));
      expect(c.canPrecheck, isTrue);

      await c.runPrecheck(ai);

      expect(sent['task'], 'documents');
      expect((sent['photos'] as List), hasLength(2)); // never the CIN
      expect(sent['declared'], {
        'vehicle': 'van',
        'plate': '245 TU 1234',
        'ptac_kg': 2600,
        'empty_weight_kg': 1400,
        'capacity_kg': 800,
        'driver_allowance_kg': 75,
      });

      final p = c.precheck!;
      expect(p.verdict, PrecheckVerdict.inconsistent);
      expect(p.readPayloadKg, 525);
      expect(p.problems.map((x) => x.field), ['ptac', 'capacity']);
      expect(p.weightsDiffer, isTrue);
      expect(c.precheckCurrent, isTrue);

      // The driver corrects with the values read: the old result is stale.
      c.applyPrecheckWeights();
      expect(c.draft.details.ptacKg, 2000);
      expect(c.precheckCurrent, isFalse);
    });

    test('an AI failure never blocks the driver', () async {
      final ai = AiAssistantService(
        config: () async => const AiConfig(url: '', key: ''),
      );
      final c = DriverOnboardingController(clock: () => DateTime(2026, 12, 16));
      await c.load();
      c.selectVehicle(VehicleType.car);
      await c.addPhoto(
        DocumentKind.registration,
        DocumentSide.front,
        photo('front'),
      );
      await c.runPrecheck(ai);
      expect(c.precheck, isNull);
      expect(c.precheckError, contains('IA non configurée'));
      expect(c.prechecking, isFalse);
    });

    test('round-trips through Firestore data', () {
      final declared = RegistrationPrecheck.declaredFor(
        VehicleType.van,
        800,
        van,
      );
      final p = RegistrationPrecheck.fromJson(
        precheckAnswer()['result'] as Map<String, dynamic>,
        declared: declared,
        checkedAt: DateTime(2026, 12, 16, 10),
      );
      final back = RegistrationPrecheck.fromJson(
        p.toJson(),
        declared: const {},
      );
      expect(back.verdict, PrecheckVerdict.inconsistent);
      expect(back.checks, hasLength(3));
      expect(back.qualityIssues, ['reflet']);
      expect(back.checkedAt, DateTime(2026, 12, 16, 10));
      expect(back.matches(VehicleType.van, 800, van), isTrue);
    });
  });
}
