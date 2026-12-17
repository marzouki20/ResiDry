import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ttttttteee/features/delivery_drivers/data/driver_live_data.dart';
import 'package:ttttttteee/features/delivery_drivers/domain/driver_insights.dart';
import 'package:ttttttteee/features/delivery_drivers/models/incident.dart';
import 'package:ttttttteee/features/delivery_drivers/models/mission.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/notifications/driver_notifications_view.dart';
import 'package:ttttttteee/features/delivery_drivers/presentation/profile/driver_profile_view.dart';

final _now = DateTime(2026, 12, 17, 12);

Mission _mission(
  String id,
  MissionStatus status, {
  DateTime? start,
  DateTime? completedAt,
}) {
  final s = start ?? _now.subtract(const Duration(hours: 3));
  return Mission(
    id: id,
    driverId: 'driver123',
    type: MissionType.collecte,
    status: status,
    lockerId: 'L1',
    residenceId: 'R1',
    residentName: 'Résident',
    apartment: 'A1',
    timeWindowStart: s,
    timeWindowEnd: s.add(const Duration(hours: 1)),
    completedAt: completedAt,
  );
}

Map<String, dynamic> _vanDriver({String status = 'active'}) => {
  'full_name': 'Sami Test',
  'status': status,
  'vehicle_type': 'van',
  'capacity_kg': 800,
  'vehicle_details': {
    'plate': '245 TU 1234',
    'licence_expiry': DateTime(2028, 1, 1).toIso8601String(),
    'insurance_expiry': _now.add(const Duration(days: 10)).toIso8601String(),
    'inspection_expiry': DateTime(2026, 12, 1).toIso8601String(),
  },
};

DriverLiveData _live(
  Map<String, dynamic>? driver, {
  List<Mission> missions = const [],
  List<Incident> incidents = const [],
}) => DriverLiveData(
  uid: 'driver123',
  driver: Stream.value(driver),
  missions: Stream.value(missions),
  incidents: Stream.value(incidents),
  phone: Future.value('+21698765432'),
  clock: () => _now,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('stats: completions, punctuality and cancellations', () {
    final start = _now.subtract(const Duration(hours: 5));
    final stats = DriverStats.from([
      _mission(
        'a',
        MissionStatus.terminee,
        start: start,
        completedAt: start.add(const Duration(minutes: 30)),
      ),
      _mission(
        'b',
        MissionStatus.terminee,
        start: start,
        completedAt: start.add(const Duration(hours: 2)),
      ),
      _mission('c', MissionStatus.annulee),
      _mission('d', MissionStatus.assignee),
    ], const []);
    expect(stats.completed, 2);
    expect(stats.cancelled, 1);
    expect(stats.onTime, 1);
    expect(stats.punctuality, 0.5);
    expect(DriverStats.from(const [], const []).punctuality, isNull);
  });

  test('notices: late mission, papers to renew, contract to sign', () {
    final driver = _vanDriver()..['contract'] = {'status': 'to_sign'};
    final notices = buildDriverNotices(
      driver: driver,
      missions: [_mission('late1', MissionStatus.acceptee)],
      incidents: const [],
      now: _now,
    );
    final kinds = notices.map((n) => n.kind).toSet();
    expect(kinds, containsAll([NoticeKind.late, NoticeKind.document]));
    expect(kinds, contains(NoticeKind.contract));
    expect(notices.where((n) => n.kind == NoticeKind.document).length, 2);
    expect(
      notices.firstWhere((n) => n.kind == NoticeKind.late).missionId,
      'late1',
    );
    // Important notices come first.
    expect(notices.first.important, isTrue);
  });

  testWidgets('profile shows the real vehicle (Camionnette), no rating', (
    tester,
  ) async {
    final live = _live(_vanDriver());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DriverProfileView(
            data: live,
            fallbackName: 'x',
            showZoneCard: false,
            onLogout: () {},
            clock: () => _now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sami Test'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('profile-vehicle')),
        matching: find.textContaining('Camionnette'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('800 kg'), findsWidgets);
    expect(find.textContaining('Scooter'), findsNothing);
    expect(find.textContaining('Note de service'), findsNothing);
    live.dispose();
  });

  testWidgets('notifications list real notices and clear the badge', (
    tester,
  ) async {
    final live = _live(
      _vanDriver(),
      missions: [_mission('late1', MissionStatus.acceptee)],
    );
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DriverNotificationsView(
            data: live,
            onOpenMission: (id) => opened = id,
            clock: () => _now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(live.unread, greaterThan(0));
    expect(find.textContaining('Visite technique'), findsWidgets);
    final late = live.notices.firstWhere((n) => n.kind == NoticeKind.late);
    await tester.tap(find.text(late.title));
    expect(opened, 'late1');
    live.dispose();
  });
}
