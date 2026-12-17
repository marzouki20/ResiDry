import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ttttttteee/features/delivery_drivers/data/driver_contract_repository.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/driver_contract.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/driver_onboarding_draft.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/contract/driver_contract_page.dart';

const uid = 'abc123xyz';

Map<String, dynamic> driverDoc() => {
  'full_name': 'Sami Trabelsi',
  'email': 'sami@example.tn',
  'status': 'active',
  'vehicle_type': 'van',
  'capacity_kg': 400,
  'vehicle_details': {
    'plate': '245 TU 1234',
    'insurance_expiry': '2027-06-01T00:00:00.000',
  },
  'compliance': {'payload_kg': 525},
  'service_zone': {
    'label': 'La Marsa',
    'latitude': 36.88,
    'longitude': 10.32,
    'radius_km': 8,
  },
  'contract': {
    'status': 'to_sign',
    'number': 'RD-2026-ABC123',
    'issued_at': '2026-12-17T09:00:00.000',
  },
};

void main() {
  group('DriverContract', () {
    test('is filled in with the approved application', () {
      final c = DriverContract.fromDriverDoc(
        uid,
        driverDoc(),
        phone: '+21698765432',
        now: DateTime(2026, 12, 17),
      );
      expect(c.number, 'RD-2026-ABC123');
      expect(c.summary['Livreur'], 'Sami Trabelsi');
      expect(c.summary['Téléphone'], '+21698765432');
      expect(c.summary['Véhicule'], 'Camionnette · 245 TU 1234');
      expect(c.summary['Charge'], '400 kg (max. carte grise 525 kg)');
      expect(c.text, contains('immatriculé 245 TU 1234'));
      expect(c.text, contains('400 kg (charge autorisée par la carte grise'));
      expect(c.text, contains('La Marsa, dans un rayon de 8 km'));
      expect(c.text, contains('01/06/2027'));
      expect(c.articles, hasLength(12));
    });

    test('the fingerprint changes with any word of the text', () {
      final a = DriverContract.fromDriverDoc(
        uid,
        driverDoc(),
        now: DateTime(2026, 12, 17),
      );
      final b = DriverContract.fromDriverDoc(uid, {
        ...driverDoc(),
        'capacity_kg': 401,
      }, now: DateTime(2026, 12, 17));
      expect(a.fingerprint, hasLength(64));
      expect(
        a.fingerprint,
        DriverContract.fromDriverDoc(
          uid,
          driverDoc(),
          now: DateTime(2026, 12, 17),
        ).fingerprint,
      );
      expect(a.fingerprint, isNot(b.fingerprint));
    });

    test('status comes from the driver document', () {
      expect(ContractStatus.fromDriverDoc(null), ContractStatus.none);
      expect(ContractStatus.fromDriverDoc(driverDoc()), ContractStatus.toSign);
      expect(
        ContractStatus.fromDriverDoc({
          'contract': {'status': 'signed'},
        }),
        ContractStatus.signed,
      );
      expect(VehicleType.fromId('van'), VehicleType.van);
    });
  });

  group('DriverContractRepository', () {
    test('signing keeps the text, its fingerprint and the signature', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('drivers').doc(uid).set(driverDoc());
      await db.collection('users').doc(uid).set({'phone': '+21698765432'});
      final repo = DriverContractRepository(firestore: db, driverUid: uid);

      final before = (await repo.load())!;
      expect(before.signed, isFalse);
      expect(before.contract.phone, '+21698765432');

      await repo.sign(
        contract: before.contract,
        signatureJpeg: Uint8List.fromList([1, 2, 3]),
      );

      final saved = (await db.collection('drivers').doc(uid).get()).data()!;
      final contract = saved['contract'] as Map<String, dynamic>;
      expect(contract['status'], 'signed');
      expect(contract['text'], before.contract.text);
      expect(contract['fingerprint'], before.contract.fingerprint);
      expect(contract['signer_name'], 'Sami Trabelsi');
      final sig =
          (await db.doc('drivers/$uid/documents/contract_signature').get())
              .data()!;
      expect(sig['content_type'], 'image/jpeg');
      expect((sig['data'] as Blob).bytes, [1, 2, 3]);

      final after = (await repo.load())!;
      expect(after.signed, isTrue);
      expect(after.signature, [1, 2, 3]);
    });
  });

  testWidgets('the driver must accept and draw a signature to sign', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final db = FakeFirebaseFirestore();
    await db.collection('drivers').doc(uid).set(driverDoc());
    var signed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: DriverContractPage(
          repository: DriverContractRepository(firestore: db, driverUid: uid),
          onSigned: () => signed = true,
          clock: () => DateTime(2026, 12, 17),
          exportSignature: (pad) async {
            expect(pad.hasSignature, isTrue);
            return Uint8List.fromList([9, 9, 9]);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('CONTRAT DE PRESTATION DE SERVICES'), findsOneWidget);

    ButtonStyleButton signButton() => tester.widget<ButtonStyleButton>(
      find.byKey(const ValueKey('contract-sign')),
    );

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('contract-sign')),
      300,
    );
    expect(signButton().onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('contract-accept')));
    await tester.pump();
    expect(signButton().onPressed, isNull); // no signature yet

    await tester.ensureVisible(
      find.byKey(const ValueKey('contract-signature')),
    );
    final pad = tester.getCenter(
      find.byKey(const ValueKey('contract-signature')),
    );
    final gesture = await tester.startGesture(pad - const Offset(90, 0));
    for (var i = 1; i <= 12; i++) {
      // A stroke that goes up and down, like a real signature.
      await gesture.moveTo(pad + Offset(-90 + i * 15.0, i.isEven ? -25 : 25));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    expect(signButton().onPressed, isNotNull);

    await tester.ensureVisible(find.byKey(const ValueKey('contract-sign')));
    await tester.tap(find.byKey(const ValueKey('contract-sign')));
    await tester.pumpAndSettle();
    expect(find.text('Contrat signé'), findsOneWidget);
    await tester.tap(find.text('Commencer'));
    await tester.pumpAndSettle();
    expect(signed, isTrue);
    final saved = (await db.collection('drivers').doc(uid).get()).data()!;
    expect((saved['contract'] as Map)['status'], 'signed');
  });
}
