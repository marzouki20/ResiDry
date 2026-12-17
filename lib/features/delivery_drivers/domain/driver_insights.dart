import 'driver_documents.dart';
import 'zone_change_request.dart';
import '../models/incident.dart';
import '../models/mission.dart';

/// Real figures of a driver, computed from their missions and incidents.
class DriverStats {
  const DriverStats({
    required this.completed,
    required this.cancelled,
    required this.onTime,
    required this.timed,
    required this.incidents,
  });

  final int completed;
  final int cancelled;

  /// Finished missions completed before the end of their time window.
  final int onTime;

  /// Finished missions whose completion time is known.
  final int timed;
  final int incidents;

  /// Share of missions finished on time, or null before the first one.
  /// This replaces a « note de service »: residents cannot rate drivers
  /// yet, so the profile shows a figure that is really measured.
  double? get punctuality => timed == 0 ? null : onTime / timed;

  factory DriverStats.from(List<Mission> missions, List<Incident> incidents) {
    var completed = 0, cancelled = 0, onTime = 0, timed = 0;
    for (final m in missions) {
      if (m.status == MissionStatus.annulee) cancelled++;
      if (m.status != MissionStatus.terminee) continue;
      completed++;
      final done = m.completedAt;
      if (done == null) continue;
      timed++;
      if (!done.isAfter(m.timeWindowEnd)) onTime++;
    }
    return DriverStats(
      completed: completed,
      cancelled: cancelled,
      onTime: onTime,
      timed: timed,
      incidents: incidents.length,
    );
  }
}

/// A paper of the driver with its end of validity.
class DocumentValidity {
  const DocumentValidity(this.label, this.expiry);

  final String label;
  final DateTime? expiry;

  /// Days left (negative once expired), or null when unknown.
  int? daysLeft(DateTime now) => expiry == null
      ? null
      : DateTime(
          expiry!.year,
          expiry!.month,
          expiry!.day,
        ).difference(DateTime(now.year, now.month, now.day)).inDays;

  static List<DocumentValidity> fromDriverDoc(Map<String, dynamic>? data) {
    final details = VehicleDetails.fromJson(data?['vehicle_details']);
    final vehicle = data?['vehicle_type'];
    return [
      if (vehicle != 'bike') ...[
        DocumentValidity('Permis de conduire', details.licenceExpiry),
        DocumentValidity('Assurance du véhicule', details.insuranceExpiry),
      ],
      if (vehicle == 'van')
        DocumentValidity('Visite technique', details.inspectionExpiry),
    ];
  }
}

enum NoticeKind { mission, late, document, zone, incident, contract, account }

/// One line of the notifications page, built from the driver's real data.
class DriverNotice {
  const DriverNotice({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.time,
    this.missionId,
    this.important = false,
  });

  final String id;
  final NoticeKind kind;
  final String title;
  final String body;
  final DateTime time;

  /// Opens this mission when tapped.
  final String? missionId;

  /// Needs an action from the driver (shown first, counted on the bell).
  final bool important;
}

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _date(DateTime t) =>
    '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year}';

DateTime? _time(Object? v) {
  if (v is String) return DateTime.tryParse(v);
  if (v is DateTime) return v;
  try {
    return (v as dynamic)?.toDate() as DateTime?; // Firestore Timestamp
  } catch (_) {
    return null;
  }
}

/// The driver's notifications, newest first: missions to accept or late,
/// papers about to expire, decisions of the administrator (account, zone,
/// incidents) and the contract.
List<DriverNotice> buildDriverNotices({
  required Map<String, dynamic>? driver,
  required List<Mission> missions,
  required List<Incident> incidents,
  required DateTime now,
}) {
  final notices = <DriverNotice>[];
  final today = DateTime(now.year, now.month, now.day);

  for (final m in missions) {
    if (m.status.isFinal) continue;
    final place = m.residenceName ?? 'Casier ${m.lockerId}';
    final window = '${_hm(m.timeWindowStart)}–${_hm(m.timeWindowEnd)}';
    if (m.timeWindowEnd.isBefore(now)) {
      notices.add(
        DriverNotice(
          id: 'late-${m.id}',
          kind: NoticeKind.late,
          title: 'Mission en retard',
          body: '${m.type.label} · $place · créneau $window dépassé.',
          time: m.timeWindowEnd,
          missionId: m.id,
          important: true,
        ),
      );
    } else if (m.status == MissionStatus.assignee &&
        !m.timeWindowStart.isBefore(today)) {
      final soon = m.timeWindowStart.difference(now).inMinutes;
      notices.add(
        DriverNotice(
          id: 'new-${m.id}',
          kind: NoticeKind.mission,
          title: soon <= 60 && soon >= 0
              ? 'Mission à accepter · dans $soon min'
              : 'Nouvelle mission à accepter',
          body:
              '${m.type.label} · $place · ${_date(m.timeWindowStart)} $window',
          time: m.createdAt ?? m.timeWindowStart,
          missionId: m.id,
          important: true,
        ),
      );
    }
  }

  for (final doc in DocumentValidity.fromDriverDoc(driver)) {
    final days = doc.daysLeft(now);
    if (days == null || days > 30) continue;
    notices.add(
      DriverNotice(
        id: 'doc-${doc.label}',
        kind: NoticeKind.document,
        title: days < 0 ? '${doc.label} expiré' : '${doc.label} bientôt expiré',
        body: days < 0
            ? 'Expiré depuis le ${_date(doc.expiry!)}. Envoyez le nouveau '
                  'document pour rester actif.'
            : 'Valable jusqu’au ${_date(doc.expiry!)} '
                  '(${days == 0 ? 'aujourd’hui' : 'dans $days jour(s)'}).',
        time: now,
        important: true,
      ),
    );
  }

  final zone = ZoneChangeRequest.fromMap(driver?['zone_change_request']);
  if (zone != null) {
    notices.add(
      DriverNotice(
        id: 'zone-${zone.status.id}',
        kind: NoticeKind.zone,
        title: switch (zone.status) {
          ZoneChangeStatus.pending => 'Changement de zone en attente',
          ZoneChangeStatus.approved => 'Nouvelle zone validée',
          ZoneChangeStatus.rejected => 'Changement de zone refusé',
        },
        body: zone.status == ZoneChangeStatus.rejected && zone.reason != null
            ? '${zone.zone.label} : ${zone.reason}'
            : zone.zone.label,
        time: zone.reviewedAt ?? zone.requestedAt ?? now,
      ),
    );
  }

  for (final i in incidents) {
    if (i.status == IncidentStatus.signale) continue;
    notices.add(
      DriverNotice(
        id: 'incident-${i.id}-${i.status.id}',
        kind: NoticeKind.incident,
        title: 'Incident ${i.status.label.toLowerCase()}',
        body: '${i.type.label} · ${i.description}',
        time: i.createdAt ?? now,
        missionId: i.missionId,
      ),
    );
  }

  final contract = driver?['contract'];
  if (contract is Map) {
    final signed = contract['status'] == 'signed';
    notices.add(
      DriverNotice(
        id: 'contract-${contract['status']}',
        kind: NoticeKind.contract,
        title: signed ? 'Contrat signé' : 'Contrat à signer',
        body:
            '${contract['number'] ?? 'Contrat de prestation'}'
            '${signed ? ' · consultable dans votre profil' : ''}',
        time:
            _time(contract['signed_at']) ?? _time(contract['issued_at']) ?? now,
        important: !signed,
      ),
    );
  }

  final verification = driver?['verification'];
  if (verification is Map && verification['status'] == 'approved') {
    notices.add(
      DriverNotice(
        id: 'account-approved',
        kind: NoticeKind.account,
        title: 'Compte livreur activé',
        body: 'Vos documents ont été validés par l’équipe ResiDry.',
        time: _time(verification['reviewed_at']) ?? now,
      ),
    );
  }

  notices.sort((a, b) {
    if (a.important != b.important) return a.important ? -1 : 1;
    return b.time.compareTo(a.time);
  });
  return notices;
}
