import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttttttteee/core/theme/app_theme.dart';
import 'package:ttttttteee/features/laundry/data/repositories/laundry_repository.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_item.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_pass_code.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_role.dart';
import 'package:ttttttteee/features/laundry/localization/laundry_locale.dart';
import 'package:ttttttteee/features/laundry/presentation/laundry_page.dart';
import 'package:ttttttteee/features/laundry/presentation/pages/laundry_workflow_page.dart';
import 'package:ttttttteee/features/laundry/presentation/widgets/laundry_qr_code.dart';
import 'package:ttttttteee/features/laundry/presentation/widgets/laundry_scan_result.dart';

import 'support/laundry_fixture.dart';

final refused = throwsA(isA<LaundryException>());

void main() {
  late LaundryFixture f;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LaundryLanguageController.instance.select('en');
    f = await LaundryFixture.create();
    await f.tariff();
    await f.as('lina').saveRequest(LaundryFixture.draft());
  });

  Future<void> ready() async {
    await f.move(LaundryStatus.deposited, LaundryStatus.processing);
    await f.move(LaundryStatus.processing, LaundryStatus.ready);
  }

  /// Past washes, already delivered.
  Future<void> history(int count) async {
    final model = (await f.read('laundry_items/R1'))!;
    for (var i = 0; i < count; i++) {
      await f.db.doc('laundry_items/OLD$i').set({
        ...model,
        'status': 'delivered',
      });
    }
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(360, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: page));
    await tester.pumpAndSettle();
  }

  group('pass', () {
    test('the code is secret, stable and different for each request', () async {
      await f.as('lina').saveRequest(LaundryFixture.draft(id: 'R2'));
      final code = await f.as('lina').getPassCode('R1');
      expect((await f.as('lina').getPassCode('R1')).code, code.code);
      expect((await f.as('lina').getPassCode('R2')).code, isNot(code.code));
      await expectLater(f.as('omar').getPassCode('R1'), refused);
      await expectLater(f.as('driver').getPassCode('R1'), refused);
      expect(LaundryPassCode.parse(code.text)!.laundryId, 'R1');
      for (final wrong in [null, '', 'https://x.y', 'RESIDRY-LAUNDRY|R1|abc']) {
        expect(LaundryPassCode.parse(wrong), isNull);
      }
      await f.as('lina').deleteRequest('R1');
      expect(await f.read('laundry_passes/R1'), isNull);
    });

    test('a delivery records whether the pass was scanned', () async {
      await ready();
      final code = await f.as('lina').getPassCode('R1');
      Future<void> deliver(LaundryPassCode? pass) => f
          .as('driver')
          .transitionStatus(
            'R1',
            expectedStatus: LaundryStatus.ready,
            newStatus: LaundryStatus.delivered,
            pass: pass,
          );
      await expectLater(deliver(LaundryPassCode('R9', code.code)), refused);
      await deliver(code);
      expect((await f.as('admin').getDetails('R1')).deliveredByQr, isTrue);
    });

    testWidgets('the driver scans and confirms', (tester) async {
      await ready();
      final code = await f.as('lina').getPassCode('R1');
      LaundryPassCode? scanned = LaundryPassCode('OTHER', code.code);
      await show(
        tester,
        LaundryLocalized(
          child: Scaffold(
            body: LaundryWorkflowView(
              repository: f.as('driver'),
              role: LaundryRole.driver,
              scan: (_) async => scanned,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Scan a pass'));
      await tester.pumpAndSettle();
      expect(
        find.text('No ready delivery matches this QR code.'),
        findsOneWidget,
      );
      scanned = code;
      await tester.tap(find.text('Scan again'));
      await tester.pumpAndSettle();
      expect(find.text('Pass found'), findsOneWidget);
      expect((await f.read('laundry_items/R1'))!['status'], 'ready');
      await tester.tap(find.text('Confirm delivery'));
      await tester.pumpAndSettle();
      expect(find.text('Delivery confirmed'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan a pass'));
      await tester.pumpAndSettle();
      expect(find.text('Already delivered'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('QR-verified delivery'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every scan result fits a small phone', (tester) async {
      final details = await f.as('admin').getDetails('R1');
      for (final language in ['en', 'fr', 'ar']) {
        await LaundryLanguageController.instance.select(language);
        for (final outcome in LaundryScanOutcome.values) {
          await show(
            tester,
            LaundryLocalized(
              child: LaundryScanResult(
                outcome: outcome,
                item: details.item,
                details: details,
              ),
            ),
          );
          expect(tester.takeException(), isNull, reason: '$language $outcome');
          await tester.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('a refused scan is never shown as delivered', (tester) async {
      await ready();
      await show(
        tester,
        LaundryLocalized(
          child: Scaffold(
            body: LaundryWorkflowView(
              repository: f.as('driver'),
              role: LaundryRole.driver,
              scan: (_) async => LaundryPassCode('R1', 'A' * 20),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Scan a pass'));
      await tester.pumpAndSettle();
      // Someone else completes the request while the result is open.
      await f.db.doc('laundry_items/R1').update({'status': 'delivered'});
      await tester.tap(find.text('Confirm delivery'));
      await tester.pumpAndSettle();
      expect(find.text('Delivery not saved'), findsOneWidget);
      expect(find.text('Delivery confirmed'), findsNothing);
    });

    testWidgets('only the resident sees the QR code', (tester) async {
      for (final (uid, codes) in [('lina', 1), ('admin', 0), ('company', 0)]) {
        await show(tester, LaundryPage(repository: f.as(uid)));
        await tester.ensureVisible(find.text('Pass').first);
        await tester.tap(find.text('Pass').first);
        await tester.pumpAndSettle();
        expect(find.byType(LaundryQrCode), findsNWidgets(codes), reason: uid);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('ratings', () {
    test('one rating, after delivery, by the owner', () async {
      Future<void> rate(String who, [int stars = 4]) =>
          f.as(who).rateRequest('R1', stars: stars, comment: ' Great ');
      await expectLater(rate('lina'), refused);
      await ready();
      await f.move(LaundryStatus.ready, LaundryStatus.delivered);
      await expectLater(rate('omar'), refused);
      await expectLater(rate('lina', 6), refused);
      await rate('lina');
      await expectLater(rate('lina', 1), refused);
      final rating = (await f.as('company').getReport()).ratings['R1']!;
      expect((rating.stars, rating.comment), (4, 'Great'));
      expect((await f.as('omar').getReport()).ratings, isEmpty);
      expect((await f.as('driver').getReport()).ratings, isEmpty);
    });

    testWidgets('a resident rates and the administrator sees it', (
      tester,
    ) async {
      await ready();
      await f.move(LaundryStatus.ready, LaundryStatus.delivered);
      await show(tester, LaundryPage(repository: f.as('lina')));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Delivered'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rate'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('star-5')));
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, 'Perfect');
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(find.text('Rate'), findsNothing);
      expect(find.text('Perfect'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await show(tester, LaundryPage(repository: f.as('admin')));
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      expect(find.text('5.0/5'), findsOneWidget);
      expect(find.text('Perfect'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('loyalty', () {
    test('ten deliveries give one free wash, used only once', () async {
      await history(9);
      await expectLater(f.as('lina').requestReward('R1'), refused);
      await history(10);
      await expectLater(f.as('omar').requestReward('R1'), refused);
      await expectLater(f.as('admin').applyReward('R1'), refused);
      await f.as('lina').saveRequest(LaundryFixture.draft(id: 'R2'));
      await f.as('lina').requestReward('R1');
      await expectLater(f.as('lina').requestReward('R2'), refused);
      await expectLater(f.as('lina').applyReward('R1'), refused);
      await f.as('admin').applyReward('R1');
      final details = await f.as('admin').getDetails('R1');
      expect(details.rewardUsed, isTrue);
      expect((details.item.priceConfirmed, details.item.price), (true, 0));
      await expectLater(f.as('lina').requestReward('R2'), refused);
    });

    test('changing the articles cancels the free price', () async {
      await history(10);
      await f.as('lina').requestReward('R1');
      await f.as('admin').applyReward('R1');
      final revision = (await f.as('lina').getDetails('R1')).revision;
      await f
          .as('lina')
          .saveRequest(LaundryFixture.draft(revision: revision, quantity: 50));
      final details = await f.as('admin').getDetails('R1');
      expect((details.rewardUsed, details.item.priceConfirmed), (false, false));
    });

    testWidgets('the resident asks and the administrator grants', (
      tester,
    ) async {
      await history(12);
      await show(tester, LaundryPage(repository: f.as('lina')));
      expect(find.text('2/10'), findsOneWidget);
      expect(find.text('Free washes available: 1'), findsOneWidget);
      await tester.ensureVisible(find.text('Use a free wash'));
      await tester.tap(find.text('Use a free wash'));
      await tester.pumpAndSettle();
      expect(find.text('Free wash requested'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await show(tester, LaundryPage(repository: f.as('admin')));
      await tester.scrollUntilVisible(
        find.text('Grant free wash'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Grant free wash'));
      await tester.pumpAndSettle();
      expect((await f.read('laundry_items/R1'))!['reward_used'], isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
