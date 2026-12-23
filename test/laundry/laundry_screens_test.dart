import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttttttteee/core/theme/app_theme.dart';
import 'package:ttttttteee/features/laundry/data/repositories/laundry_repository.dart';
import 'package:ttttttteee/features/laundry/data/services/laundry_api.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_complaint.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_item.dart';
import 'package:ttttttteee/features/laundry/localization/laundry_locale.dart';
import 'package:ttttttteee/features/laundry/presentation/laundry_page.dart';
import 'package:ttttttteee/features/laundry/presentation/widgets/laundry_payment.dart';

import 'support/laundry_fixture.dart';

void main() {
  late LaundryFixture f;
  final language = LaundryLanguageController.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await language.select('en');
    f = await LaundryFixture.create();
    await f.tariff();
    await f.as('lina').saveRequest(LaundryFixture.draft());
  });

  void phone(WidgetTester tester, [Size size = const Size(360, 780)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> open(WidgetTester tester, String uid, {LaundryApi? api}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: LaundryPage(repository: f.as(uid, api: api)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  const titles = {
    'lina': ('Welcome, Lina', 'Bienvenue, Lina', 'مرحبًا، Lina'),
    'admin': ('Laundry management', 'Gestion du linge', 'إدارة الغسيل'),
  };

  for (final uid in ['lina', 'admin', 'company', 'driver']) {
    testWidgets('$uid: small phone, three languages, no overflow', (
      tester,
    ) async {
      phone(tester);
      await open(tester, uid);
      for (final (index, code) in ['en', 'fr', 'ar'].indexed) {
        await tester.tap(find.byKey(const ValueKey('laundry-language')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(LaundryLanguageController.languages[code]!).last,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final title = titles[uid];
        if (title != null) {
          expect(
            find.text([title.$1, title.$2, title.$3][index]),
            findsWidgets,
          );
        }
        final context = tester.element(
          find.byKey(const ValueKey('laundry-language')),
        );
        expect(
          Directionality.of(context),
          code == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
        await tester.pumpAndSettle();
      }
      expect(
        (await SharedPreferences.getInstance()).getString('laundry_language'),
        'ar',
      );
    });
  }

  testWidgets('no French remains on the English screens', (tester) async {
    phone(tester, const Size(420, 4000));
    final french = RegExp(
      r'[éèêàçù]|\b(Lavage|Livr|Aucun|Demande|Modifier|Supprimer|Tarifs?\b)',
    );
    for (final uid in ['lina', 'admin', 'company', 'driver']) {
      await open(tester, uid);
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');
      expect(texts.where(french.hasMatch), isEmpty, reason: uid);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the company starts treatment and the change is live', (
    tester,
  ) async {
    phone(tester, const Size(420, 2000));
    await open(tester, 'company');
    await tapOn(tester, find.text('Start treatment'));
    expect(
      (await f.as('admin').getDetails('R1')).item.status,
      LaundryStatus.processing,
    );
    expect(find.text('Mark as ready'), findsOneWidget);
    // Changed on another phone: this screen follows without a refresh.
    await f.move(LaundryStatus.processing, LaundryStatus.ready);
    await tester.pumpAndSettle();
    expect(find.text('Mark as ready'), findsNothing);
  });

  testWidgets('the administrator confirms a price', (tester) async {
    phone(tester, const Size(420, 2000));
    await open(tester, 'admin');
    await tapOn(tester, find.text('Confirm price'));
    expect(find.textContaining('6.000 DT'), findsWidgets);
    expect(find.text('Confirm price'), findsNothing);
  });

  testWidgets('a resident creates a request', (tester) async {
    phone(tester, const Size(420, 1600));
    await open(tester, 'omar');
    await tapOn(tester, find.text('New request'));
    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sub-pages open without errors for the administrator', (
    tester,
  ) async {
    phone(tester);
    await f
        .as('lina')
        .createComplaint(
          laundryId: 'R1',
          reason: ComplaintReason.damaged,
          description: 'The collar is torn.',
        );
    await open(tester, 'admin');
    for (final label in ['Dashboard', 'Complaints', 'Tariffs']) {
      await tapOn(tester, find.widgetWithText(TextButton, label).first);
      expect(tester.takeException(), isNull, reason: label);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('an account without a profile sees a clear message', (
    tester,
  ) async {
    await open(tester, 'unknown');
    expect(find.text('Laundry is unavailable'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('payment shows the charge, opens Stripe and confirms', (
    tester,
  ) async {
    phone(tester);
    var paid = false;
    final opened = <Uri>[];
    final api = LaundryApi(
      baseUrl: 'https://laundry.example',
      token: () async => 'token',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/quote')) {
          return http.Response(
            '{"totalMillimes":6000,"chargeMinor":180,"chargeCurrency":"eur","available":true}',
            200,
          );
        }
        if (path.endsWith('/checkout')) {
          return http.Response(
            '{"url":"https://checkout.stripe.com/c/1"}',
            200,
          );
        }
        return http.Response('{"state":"${paid ? 'paid' : 'pending'}"}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LaundryLocalized(
          child: LaundryPaymentDialog(
            api: api,
            laundryId: 'R1',
            openUrl: (url) async {
              opened.add(url);
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('6.000 DT'), findsOneWidget);
    expect(find.textContaining('1.80 EUR'), findsOneWidget);
    await tester.tap(find.text('Continue to Stripe'));
    await tester.pumpAndSettle();
    expect(opened.single.host, 'checkout.stripe.com');
    await tester.tap(find.text('I have paid'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('not confirmed this payment yet'),
      findsOneWidget,
    );
    paid = true;
    await tester.tap(find.text('I have paid'));
    await tester.pumpAndSettle();
    expect(find.text('Payment confirmed'), findsOneWidget);
  });

  testWidgets('a resident saves notification choices', (tester) async {
    phone(tester);
    await open(tester, 'lina');
    await tapOn(tester, find.text('Notifications'));
    await tester.tap(find.text('Text me'));
    await tester.enterText(find.byType(TextField).last, '12');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Laundry updates'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '+216 20 000 000');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Laundry updates'), findsNothing);
    expect((await f.as('lina').getPreferences()).phone, '+21620000000');
  });
}
