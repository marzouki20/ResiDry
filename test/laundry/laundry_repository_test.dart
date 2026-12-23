import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ttttttteee/features/laundry/data/repositories/laundry_repository.dart';
import 'package:ttttttteee/features/laundry/data/services/laundry_api.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_account.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_complaint.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_item.dart';
import 'package:ttttttteee/features/laundry/domain/models/laundry_sorting.dart';

import 'support/laundry_fixture.dart';

final refused = throwsA(isA<LaundryException>());

void main() {
  late LaundryFixture f;
  setUp(() async => f = await LaundryFixture.create());

  test(
    'a request goes from deposit to delivery with its full history',
    () async {
      await f.tariff();
      await f.as('lina').saveRequest(LaundryFixture.draft());
      var report = await f.as('lina').getReport();
      expect(report.workloads.single.item.residentName, 'Lina');
      expect(report.workloads.single.item.priceConfirmed, isFalse);

      await f.as('admin').confirmPrice('R1');
      expect((await f.as('admin').getDetails('R1')).item.price, 6);

      await f.move(LaundryStatus.deposited, LaundryStatus.processing);
      await f.move(LaundryStatus.processing, LaundryStatus.ready);
      await f.move(LaundryStatus.ready, LaundryStatus.delivered);
      final details = await f.as('lina').getDetails('R1');
      expect(details.item.status, LaundryStatus.delivered);
      expect(details.history.map((h) => h.newStatus), LaundryStatus.values);
      expect(
        details.actorNames.values,
        containsAll(['Lina', 'Clean Co', 'Sami']),
      );
      report = await f.as('admin').getReport();
      expect(report.history['R1'], hasLength(4));
    },
  );

  test('amounts stay hidden from residents and drivers', () async {
    await f.tariff();
    await f.as('admin').saveRequest(LaundryFixture.draft());
    final item = (await f.as('lina').getDetails('R1'));
    expect(item.item.priceConfirmed, isTrue);
    expect(item.item.price, 0);
    expect(item.lines.single.totalMillimes, isNull);
    await expectLater(f.as('lina').getTariffs(), refused);
    expect((await f.as('company').getDetails('R1')).item.price, 6);
  });

  test('each account only sees and changes what its role allows', () async {
    await f.as('lina').saveRequest(LaundryFixture.draft());
    expect((await f.as('omar').getReport()).workloads, isEmpty);
    expect((await f.as('driver').getReport()).workloads, isEmpty);
    expect((await f.as('company').getReport()).workloads, hasLength(1));
    await expectLater(f.as(null).getReport(), refused);
    await expectLater(f.as('omar').deleteRequest('R1'), refused);
    await expectLater(f.as('company').deleteRequest('R1'), refused);
    await expectLater(
      f.as('omar').saveRequest(LaundryFixture.draft(id: 'R2')),
      refused,
    );
    await expectLater(
      f
          .as('driver')
          .transitionStatus(
            'R1',
            expectedStatus: LaundryStatus.deposited,
            newStatus: LaundryStatus.processing,
          ),
      refused,
    );
  });

  test('a stale screen cannot overwrite a newer change', () async {
    await f.as('lina').saveRequest(LaundryFixture.draft());
    await f
        .as('lina')
        .saveRequest(LaundryFixture.draft(revision: 1, quantity: 3));
    await expectLater(
      f.as('lina').saveRequest(LaundryFixture.draft(revision: 1, quantity: 9)),
      refused,
    );
    expect((await f.as('lina').getDetails('R1')).lines.single.quantity, 3);
    await f.move(LaundryStatus.deposited, LaundryStatus.processing);
    await expectLater(
      f.move(LaundryStatus.deposited, LaundryStatus.processing),
      refused,
    );
    await expectLater(
      f.as('lina').saveRequest(LaundryFixture.draft(revision: 3, quantity: 4)),
      refused,
    );
  });

  test(
    'changed articles lose their price, a new tariff never does it',
    () async {
      await f.tariff();
      await f.as('admin').saveRequest(LaundryFixture.draft());
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await f.tariff(price: 9000);
      await f.as('admin').saveRequest(LaundryFixture.draft(revision: 1));
      expect((await f.as('admin').getDetails('R1')).item.price, 6);
      await f
          .as('lina')
          .saveRequest(LaundryFixture.draft(revision: 2, quantity: 5));
      expect((await f.read('laundry_items/R1'))!['price_confirmed'], isFalse);
      await f.as('admin').confirmPrice('R1');
      expect((await f.as('admin').getDetails('R1')).item.price, 13.5);
    },
  );

  test('a price cannot be confirmed without a tariff', () async {
    await f.as('lina').saveRequest(LaundryFixture.draft());
    await expectLater(f.as('admin').confirmPrice('R1'), refused);
  });

  test('a payment locks the articles and forbids deletion', () async {
    await f.tariff();
    await f.as('admin').saveRequest(LaundryFixture.draft());
    await f.payment('pending');
    await expectLater(
      f.as('lina').saveRequest(LaundryFixture.draft(revision: 1, quantity: 9)),
      refused,
    );
    await expectLater(f.as('lina').deleteRequest('R1'), refused);
    await expectLater(f.as('admin').deleteRequest('R1'), refused);
    expect(
      (await f.as('lina').getReport()).details['R1']!.paymentState,
      'pending',
    );
  });

  test('deleting a deposit removes everything attached to it', () async {
    await f.tariff();
    await f.as('admin').saveRequest(LaundryFixture.draft());
    await f.as('lina').deleteRequest('R1');
    expect(await f.read('laundry_items/R1'), isNull);
    expect(await f.read('laundry_pricing/R1'), isNull);
    expect(await f.read('laundry_events/R1_1'), isNull);
  });

  test('care labels are signed by the person who checked them', () async {
    await f.as('lina').saveRequest(LaundryFixture.draft());
    const profile = LaundrySortingProfile(
      color: LaundryColorFamily.white,
      fabric: LaundryFabric.cotton,
      cycle: LaundryWashCycle.normal,
      maxTemperatureC: 40,
      dyeTransferRisk: LaundryDyeTransferRisk.low,
      washSeparately: false,
    );
    Future<void> save(String who) => f
        .as(who)
        .saveSortingProfile(
          requestId: 'R1',
          lineId: 'L1',
          expectedRevision: 1,
          profile: profile,
        );
    await expectLater(save('lina'), refused);
    await save('company');
    final data = await f.as('admin').getSortingData();
    expect(data.lots.single.profile!.verifiedByUserId, 'company');
    expect(data.plan.groups, hasLength(1));
  });

  test('a complaint is reviewed, decided and protects its request', () async {
    await f.as('lina').saveRequest(LaundryFixture.draft());
    Future<String> open(String who) => f
        .as(who)
        .createComplaint(
          laundryId: 'R1',
          reason: ComplaintReason.damaged,
          description: 'The collar is torn.',
          lineId: 'L1',
        );
    await expectLater(open('omar'), refused);
    final id = await open('lina');
    await expectLater(open('lina'), refused);
    await expectLater(f.as('lina').deleteRequest('R1'), refused);
    await expectLater(f.as('omar').getComplaintDetails(id), refused);

    final admin = f.as('admin');
    await admin.advanceComplaint(
      id,
      expectedRevision: 1,
      newStatus: ComplaintStatus.reviewing,
    );
    await expectLater(
      admin.advanceComplaint(
        id,
        expectedRevision: 2,
        newStatus: ComplaintStatus.resolved,
      ),
      refused,
    );
    await admin.advanceComplaint(
      id,
      expectedRevision: 2,
      newStatus: ComplaintStatus.resolved,
      decisionReason: 'The shirt will be replaced.',
    );
    var details = await f.as('lina').getComplaintDetails(id);
    expect(details.complaint.garmentSnapshot, 'Shirts');
    expect(details.events.map((e) => e.newStatus), [
      ComplaintStatus.submitted,
      ComplaintStatus.reviewing,
      ComplaintStatus.resolved,
    ]);
    expect(details.complaint.residentSeenRevision, 1);
    await f.as('lina').markComplaintSeen(id, expectedRevision: 3);
    details = await f.as('lina').getComplaintDetails(id);
    expect(details.complaint.residentSeenRevision, 3);
  });

  test('a file that is not a photo is refused', () async {
    await f.as('lina').saveRequest(LaundryFixture.draft());
    await expectLater(
      f
          .as('lina')
          .createComplaint(
            laundryId: 'R1',
            reason: ComplaintReason.damaged,
            description: 'The collar is torn.',
            photos: [
              ComplaintPhoto(
                bytes: Uint8List.fromList([1, 2, 3]),
                mimeType: 'image/jpeg',
              ),
            ],
          ),
      refused,
    );
    expect((await f.read('laundry_items/R1'))!['has_complaint'], isFalse);
  });

  test('profiles list residents and keep notification choices', () async {
    await f.as('lina').publishProfile('ar');
    await f.as('company').publishProfile('en');
    final residents = await f.as('admin').getResidents();
    expect(residents.map((r) => r.name), ['Lina']);
    await expectLater(f.as('lina').getResidents(), refused);
    await expectLater(
      f
          .as('lina')
          .savePreferences(const LaundryPreferences(sms: true, phone: '12')),
      refused,
    );
    await f
        .as('lina')
        .savePreferences(
          const LaundryPreferences(
            email: false,
            sms: true,
            phone: '+21620000000',
          ),
        );
    await f.as('lina').publishProfile('fr');
    final saved = await f.as('lina').getPreferences();
    expect(
      (saved.email, saved.sms, saved.phone),
      (false, true, '+21620000000'),
    );
    expect((await f.read('laundry_profiles/lina'))!['language'], 'fr');
  });

  test(
    'status changes are announced, and a failure never blocks them',
    () async {
      final calls = <http.Request>[];
      final api = LaundryApi(
        baseUrl: 'https://laundry.example/',
        token: () async => 'token',
        client: MockClient((request) async {
          calls.add(request);
          return http.Response('{"error":"server_error"}', 500);
        }),
      );
      await f.as('lina', api: api).saveRequest(LaundryFixture.draft());
      await pumpEventQueue();
      expect(calls.single.url.path, '/api/laundry/events/R1_1/notify');
      expect(calls.single.headers['Authorization'], 'Bearer token');
      expect(await f.read('laundry_items/R1'), isNotNull);
    },
  );

  test('only a Stripe address is ever opened', () async {
    LaundryApi api(String body, [int status = 200]) => LaundryApi(
      baseUrl: 'https://laundry.example',
      token: () async => 'token',
      client: MockClient((_) async => http.Response(body, status)),
    );
    Matcher code(String value) => throwsA(
      isA<LaundryApiException>().having((e) => e.code, 'code', value),
    );
    expect(
      (await api('{"url":"https://checkout.stripe.com/c/1"}').checkout('R1'))
          .host,
      'checkout.stripe.com',
    );
    await expectLater(
      api('{"url":"https://evil.example/c/1"}').checkout('R1'),
      code('invalid_response'),
    );
    await expectLater(
      api('{"error":"already_paid"}', 409).checkout('R1'),
      code('already_paid'),
    );
    await expectLater(api('<html>').quote('R1'), code('connection_failed'));
    await expectLater(
      LaundryApi(baseUrl: '').quote('R1'),
      code('not_configured'),
    );
  });
}
