import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/mission_repository.dart';
import '../../data/incident_repository.dart';
import '../../data/route_service.dart';
import '../../domain/mission_stops.dart';
import '../../models/incident.dart';
import '../../models/mission.dart';
import '../incidents/my_incidents_page.dart';
import '../incidents/report_incident_page.dart';
import '../navigation/mission_navigation.dart';
import '../navigation/navigation_page.dart';
import 'mission_ui.dart';

/// Reasons offered when cancelling; « Autre » asks for free text.
const missionCancelReasons = [
  'Résident absent',
  'Casier inaccessible',
  'Casier en panne',
  'Linge non déposé',
  'Problème de véhicule',
];

/// One mission, live from Firestore: resident, apartment, time window,
/// locker, the step timeline and the next action.
class MissionDetailPage extends StatefulWidget {
  const MissionDetailPage({
    super.key,
    required this.missionId,
    required this.repository,
    this.onOpenLocker,
    this.incidents,
    this.onNavigate,
    this.clock = DateTime.now,
  });

  final String missionId;

  /// Opens the in-app GPS; null uses [NavigationPage]. Replaced in tests.
  final MissionNavigator? onNavigate;
  final MissionRepository repository;

  /// Null: the app's incidents (hidden when Firebase is not set up).
  final IncidentRepository? incidents;
  final ValueChanged<String>? onOpenLocker;
  final DateTime Function() clock;

  static Future<void> open(
    BuildContext context, {
    required String missionId,
    required MissionRepository repository,
    ValueChanged<String>? onOpenLocker,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MissionDetailPage(
          missionId: missionId,
          repository: repository,
          onOpenLocker: onOpenLocker,
        ),
      ),
    );
  }

  @override
  State<MissionDetailPage> createState() => _MissionDetailPageState();
}

class _MissionDetailPageState extends State<MissionDetailPage> {
  late final Stream<Mission?> _mission = widget.repository.streamMission(
    widget.missionId,
  );
  late final IncidentRepository? _incidents =
      widget.incidents ?? (Firebase.apps.isEmpty ? null : IncidentRepository());
  Stream<List<Incident>>? _missionIncidents;

  Stream<List<Incident>> _incidentsOf(Mission m) =>
      _missionIncidents ??= _incidents!.streamForMission(m.id, m.driverId);

  Future<void> _reportIncident(Mission mission) async {
    final incident = await ReportIncidentPage.open(
      context,
      mission: mission,
      repository: _incidents!,
    );
    if (incident != null) {
      _snack('Incident signalé. L’équipe ResiDry va le traiter.');
    }
  }

  bool _busy = false;

  /// Route profile of the driver's vehicle (bike paths for bikes).
  RouteProfile _profile = RouteProfile.car;
  bool _profileLoaded = false;

  void _loadProfile(String driverId) {
    if (_profileLoaded || Firebase.apps.isEmpty || driverId.isEmpty) return;
    _profileLoaded = true;
    FirebaseFirestore.instance
        .collection('drivers')
        .doc(driverId)
        .get()
        .then((doc) {
          final vehicle = doc.data()?['vehicle_type'] as String?;
          if (mounted) {
            setState(() => _profile = RouteProfile.forVehicle(vehicle));
          }
        })
        .catchError((Object _) {});
  }

  Future<void> _navigate(Mission m, MissionStop stop) => navigateMission(
    context,
    mission: m,
    stop: stop,
    repository: widget.repository,
    profile: _profile,
    navigate: widget.onNavigate,
    onMessage: _snack,
  );

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _update(
    Mission mission,
    MissionStatus status, {
    String? reason,
  }) async {
    setState(() => _busy = true);
    try {
      await widget.repository.updateStatus(
        mission.id,
        status,
        cancelReason: reason,
      );
      _snack(switch (status) {
        MissionStatus.acceptee => 'Mission acceptée.',
        MissionStatus.enRoute => 'Mission démarrée. Bonne route !',
        MissionStatus.arrivee => 'Arrivée enregistrée. Ouvrez le casier.',
        MissionStatus.terminee => 'Mission terminée. Merci !',
        MissionStatus.annulee => 'Mission annulée.',
        _ => 'Statut mis à jour.',
      });
    } on InvalidMissionTransition catch (error) {
      _snack('$error La mission a peut-être changé entre-temps.');
    } on FirebaseException catch (error) {
      _snack(
        error.code == 'permission-denied'
            ? 'Action refusée par Firebase (règles Firestore).'
            : 'Mise à jour impossible. Vérifiez votre connexion.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _next(Mission mission) async {
    final next = mission.status.next;
    if (next == null) return;
    if (next == MissionStatus.terminee) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Terminer la mission ?'),
          content: Text(
            mission.type == MissionType.collecte
                ? 'Confirmez que vous avez récupéré le linge du casier '
                      '${mission.lockerId}.'
                : 'Confirmez que le linge est déposé dans le casier '
                      '${mission.lockerId}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Retour'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: missionSuccess),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmer'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _update(mission, next);
  }

  Future<void> _cancel(Mission mission) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _CancelDialog(),
    );
    if (reason == null || reason.trim().isEmpty) return;
    await _update(mission, MissionStatus.annulee, reason: reason);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Mission?>(
      stream: _mission,
      builder: (context, snapshot) {
        final mission = snapshot.data;
        return Scaffold(
          backgroundColor: AppColors.canvas,
          appBar: AppBar(
            backgroundColor: AppColors.canvas,
            surfaceTintColor: Colors.transparent,
            title: Text(
              mission == null ? 'Mission' : mission.type.label,
              style: const TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          body: snapshot.hasError
              ? const Center(child: Text('Impossible de charger la mission.'))
              : !snapshot.hasData &&
                    snapshot.connectionState != ConnectionState.active
              ? const Center(child: CircularProgressIndicator())
              : mission == null
              ? const Center(child: Text('Cette mission n’existe plus.'))
              : _body(mission),
          bottomNavigationBar: mission == null || mission.status.isFinal
              ? null
              : _actions(mission),
        );
      },
    );
  }

  Widget _body(Mission m) {
    _loadProfile(m.driverId);
    final now = widget.clock();
    final late = m.isLate(now);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: m.typeColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(m.typeIcon, color: m.typeColor, size: 26),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                m.type == MissionType.collecte
                    ? 'Récupérer le linge sale au casier'
                    : 'Déposer le linge propre au casier',
                style: const TextStyle(
                  color: AppColors.navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            MissionBadge(
              text: m.status.label,
              color: m.status.color,
              icon: m.status.icon,
            ),
          ],
        ),
        const SizedBox(height: 16),
        _Section(
          children: [
            _InfoRow(
              icon: Icons.person_outline_rounded,
              label: 'Résident',
              value: m.residentName,
            ),
            _InfoRow(
              icon: Icons.door_front_door_outlined,
              label: 'Appartement',
              value: m.apartment,
            ),
            _InfoRow(
              icon: Icons.schedule_rounded,
              label: 'Créneau',
              value:
                  '${formatDay(m.timeWindowStart, now)}, '
                  '${formatHm(m.timeWindowStart)} – ${formatHm(m.timeWindowEnd)}',
              valueColor: late ? missionDanger : null,
              trailing: late
                  ? const MissionBadge(
                      text: 'En retard',
                      color: missionDanger,
                      icon: Icons.warning_amber_rounded,
                    )
                  : null,
            ),
            _InfoRow(
              icon: Icons.lock_outline_rounded,
              label: 'Casier',
              value: m.lockerId,
              hint: [
                m.residenceName ?? 'Résidence ${m.residenceId}',
                ?m.lockerLocation,
              ].join(' · '),
            ),
            _InfoRow(
              icon: Icons.flag_outlined,
              label: 'Priorité',
              value: m.priority.label,
              valueColor: switch (m.priority) {
                MissionPriority.urgente => missionDanger,
                MissionPriority.haute => missionOrange,
                MissionPriority.normale => null,
              },
            ),
          ],
        ),
        if (!m.status.isFinal) ...[
          const SizedBox(height: 16),
          _RouteSection(
            mission: m,
            profile: _profile,
            onNavigate: (stop) => _navigate(m, stop),
          ),
        ],
        if (m.status == MissionStatus.arrivee &&
            widget.onOpenLocker != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.navy,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => widget.onOpenLocker!(m.lockerId),
            icon: const Icon(Icons.lock_open_rounded),
            label: Text('Ouvrir le casier ${m.lockerId}'),
          ),
        ],
        if (_incidents != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: missionOrange,
              side: const BorderSide(color: missionOrange),
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => _reportIncident(m),
            icon: const Icon(Icons.report_problem_outlined),
            label: const Text(
              'Signaler un incident',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          StreamBuilder<List<Incident>>(
            stream: _incidentsOf(m),
            builder: (context, snapshot) {
              final incidents = snapshot.data ?? const <Incident>[];
              if (incidents.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  Text(
                    'Incidents signalés (${incidents.length})',
                    style: const TextStyle(
                      color: AppColors.navy,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final incident in incidents)
                    IncidentTile(
                      incident: incident,
                      now: now,
                      repository: _incidents,
                      onTap: () =>
                          showIncidentDetails(context, incident, _incidents),
                    ),
                ],
              );
            },
          ),
        ],
        const SizedBox(height: 16),
        const Text(
          'Suivi',
          style: TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 8),
        _Section(children: [_Timeline(mission: m)]),
        if (m.status == MissionStatus.annulee) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: missionDanger.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: missionDanger.withValues(alpha: 0.3)),
            ),
            child: Text(
              'Motif d’annulation : ${m.cancelReason ?? '—'}',
              style: const TextStyle(
                color: missionDanger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _actions(Mission m) {
    final next = m.status.next;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Row(
          children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: missionDanger,
                side: const BorderSide(color: missionDanger),
                padding: const EdgeInsets.symmetric(
                  vertical: 15,
                  horizontal: 18,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _busy ? null : () => _cancel(m),
              child: const Text('Annuler'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: next == MissionStatus.terminee
                      ? missionSuccess
                      : AppColors.navy,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _busy || next == null ? null : () => _next(m),
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(next?.icon ?? Icons.check),
                label: Text(
                  m.status.actionLabel ?? '',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The places of the mission in order, with the in-app GPS.
class _RouteSection extends StatelessWidget {
  const _RouteSection({
    required this.mission,
    required this.profile,
    required this.onNavigate,
  });

  final Mission mission;
  final RouteProfile profile;
  final ValueChanged<MissionStop> onNavigate;

  @override
  Widget build(BuildContext context) {
    final stops = mission.stops;
    final current = mission.currentStop;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.route_rounded, color: navBlue),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Itinéraire',
                  style: TextStyle(
                    color: AppColors.navy,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                profile.label,
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < stops.length; i++)
            _StopRow(
              rank: i + 1,
              stop: stops[i],
              isCurrent: current != null && stops[i].kind == current.kind,
              isLast: i == stops.length - 1,
              onNavigate: () => onNavigate(stops[i]),
            ),
          if (current != null && current.canNavigate) ...[
            const SizedBox(height: 6),
            FilledButton.icon(
              key: const Key('start-gps'),
              style: FilledButton.styleFrom(
                backgroundColor: navBlue,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () => onNavigate(current),
              icon: const Icon(Icons.navigation_rounded),
              label: Text(
                'Démarrer le GPS vers ${current.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ] else if (current != null) ...[
            const SizedBox(height: 6),
            const Text(
              'Position GPS inconnue pour cette adresse.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }
}

class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.rank,
    required this.stop,
    required this.isCurrent,
    required this.isLast,
    required this.onNavigate,
  });

  final int rank;
  final MissionStop stop;
  final bool isCurrent;
  final bool isLast;
  final VoidCallback onNavigate;

  @override
  Widget build(BuildContext context) {
    final color = isCurrent ? navBlue : AppColors.muted;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: isCurrent ? navBlue : AppColors.line,
                child: Icon(
                  stop.kind == StopKind.residence
                      ? Icons.apartment_rounded
                      : Icons.local_laundry_service_rounded,
                  size: 15,
                  color: isCurrent ? Colors.white : AppColors.navy,
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: AppColors.line,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 6 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$rank. ${stop.action}${isCurrent ? ' · prochaine étape' : ''}',
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    stop.title,
                    style: const TextStyle(
                      color: AppColors.navy,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (stop.address != null)
                    Text(
                      stop.address!,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 13,
                      ),
                    ),
                  if (stop.detail != null && stop.detail!.isNotEmpty)
                    Text(
                      stop.detail!,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (stop.canNavigate)
            Align(
              alignment: Alignment.topCenter,
              child: IconButton(
                tooltip: 'GPS vers ${stop.title}',
                onPressed: onNavigate,
                icon: Icon(Icons.navigation_outlined, color: color),
              ),
            ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(children: children),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.hint,
    this.valueColor,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? hint;
  final Color? valueColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(icon, color: AppColors.cyan, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                Text(
                  value,
                  style: TextStyle(
                    color: valueColor ?? AppColors.navy,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                if (hint != null)
                  Text(
                    hint!,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Every step with the time it was recorded.
class _Timeline extends StatelessWidget {
  const _Timeline({required this.mission});

  final Mission mission;

  static const _labels = {
    MissionStatus.assignee: 'Mission assignée',
    MissionStatus.acceptee: 'Acceptée',
    MissionStatus.enRoute: 'Démarrée',
    MissionStatus.arrivee: 'Arrivé au casier',
    MissionStatus.terminee: 'Terminée',
    MissionStatus.annulee: 'Annulée',
  };

  @override
  Widget build(BuildContext context) {
    final m = mission;
    final cancelled = m.status == MissionStatus.annulee;
    final steps = [
      MissionStatus.assignee,
      MissionStatus.acceptee,
      MissionStatus.enRoute,
      MissionStatus.arrivee,
      cancelled ? MissionStatus.annulee : MissionStatus.terminee,
    ];
    return Column(
      children: [
        for (final step in steps)
          if (!cancelled ||
              step == MissionStatus.annulee ||
              m.timeOf(step) != null ||
              step == MissionStatus.assignee)
            _step(step, m),
      ],
    );
  }

  Widget _step(MissionStatus step, Mission m) {
    final reached =
        step == MissionStatus.assignee ||
        (m.status == MissionStatus.annulee
            ? m.timeOf(step) != null || step == MissionStatus.annulee
            : m.status.index >= step.index);
    final time = m.timeOf(step);
    final color = reached
        ? (step == MissionStatus.annulee ? missionDanger : step.color)
        : AppColors.line;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: reached ? color.withValues(alpha: 0.14) : AppColors.canvas,
              border: Border.all(color: color),
            ),
            child: Icon(step.icon, size: 16, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _labels[step]!,
              style: TextStyle(
                color: reached ? AppColors.navy : AppColors.muted,
                fontWeight: reached ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            time == null ? (reached ? '—' : '') : formatHm(time),
            style: const TextStyle(
              color: AppColors.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Cancel dialog: the reason is mandatory (preset or free text).
class _CancelDialog extends StatefulWidget {
  const _CancelDialog();

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final _controller = TextEditingController();
  String? _preset;

  String get _reason => _controller.text.trim();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Annuler la mission'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Indiquez le motif. Il sera visible par l’administrateur.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final reason in missionCancelReasons)
                  ChoiceChip(
                    label: Text(reason),
                    selected: _preset == reason,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() {
                      _preset = reason;
                      _controller.text = reason;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('cancel-reason'),
              controller: _controller,
              maxLines: 2,
              onChanged: (_) => setState(() => _preset = null),
              decoration: const InputDecoration(
                labelText: 'Motif (obligatoire)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Retour'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: missionDanger),
          onPressed: _reason.isEmpty
              ? null
              : () => Navigator.pop(context, _reason),
          child: const Text('Confirmer l’annulation'),
        ),
      ],
    );
  }
}
