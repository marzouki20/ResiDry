import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/incident_repository.dart';
import '../../models/incident.dart';
import '../missions/mission_ui.dart';
import 'report_incident_page.dart' show severityColor;

String formatIncidentDate(DateTime? date, DateTime now) {
  if (date == null) return 'À l’instant';
  return '${formatDay(date, now)} à ${formatHm(date)}';
}

extension IncidentStatusUi on IncidentStatus {
  Color get color => switch (this) {
    IncidentStatus.signale => missionOrange,
    IncidentStatus.enCours => AppColors.cyan,
    IncidentStatus.resolu => missionSuccess,
  };
}

/// « Mes incidents »: everything the driver reported, latest first.
class MyIncidentsPage extends StatefulWidget {
  const MyIncidentsPage({
    super.key,
    required this.uid,
    required this.repository,
    this.clock = DateTime.now,
  });

  final String uid;
  final IncidentRepository repository;
  final DateTime Function() clock;

  @override
  State<MyIncidentsPage> createState() => _MyIncidentsPageState();
}

class _MyIncidentsPageState extends State<MyIncidentsPage> {
  late final Stream<List<Incident>> _incidents = widget.repository
      .streamMyIncidents(widget.uid);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Incident>>(
      stream: _incidents,
      builder: (context, snapshot) {
        final incidents = snapshot.data ?? const <Incident>[];
        final open = incidents
            .where((i) => i.status != IncidentStatus.resolu)
            .length;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Text(
              snapshot.hasData
                  ? '${incidents.length} signalement(s) · $open en attente'
                  : 'Vos signalements',
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            if (snapshot.hasError)
              const _Empty(
                icon: Icons.lock_outline_rounded,
                text:
                    'Impossible de charger vos incidents. Vérifiez les '
                    'règles Firestore (incidents).',
              )
            else if (!snapshot.hasData)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (incidents.isEmpty)
              const _Empty(
                icon: Icons.verified_outlined,
                text:
                    'Aucun incident signalé.\nEn cas de problème, ouvrez la '
                    'mission puis « Signaler un incident ».',
              )
            else
              for (final incident in incidents)
                IncidentTile(
                  incident: incident,
                  now: widget.clock(),
                  repository: widget.repository,
                  onTap: () =>
                      showIncidentDetails(context, incident, widget.repository),
                ),
          ],
        );
      },
    );
  }
}

/// Bottom sheet with the full description and photo.
Future<void> showIncidentDetails(
  BuildContext context,
  Incident incident,
  IncidentRepository repository,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: incident.photoUrl == null ? 0.45 : 0.8,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Row(
            children: [
              Icon(incident.type.icon, color: AppColors.navy),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  incident.type.label,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
              MissionBadge(
                text: incident.status.label,
                color: incident.status.color,
                icon: Icons.circle,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            [
              formatIncidentDate(incident.createdAt, DateTime.now()),
              if (incident.residentName != null) incident.residentName!,
              if (incident.lockerId != null) 'Casier ${incident.lockerId}',
            ].join(' · '),
            style: const TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 14),
          Text(
            incident.description,
            style: const TextStyle(color: AppColors.navy, height: 1.4),
          ),
          if (incident.ai != null) ...[
            const SizedBox(height: 12),
            _AiSummary(ai: incident.ai!),
          ],
          if (incident.photoUrl != null) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: InteractiveViewer(
                child: IncidentPhoto(
                  photoUrl: incident.photoUrl!,
                  repository: repository,
                  fit: BoxFit.contain,
                  placeholder: const SizedBox(
                    height: 220,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: const SizedBox(
                    height: 120,
                    child: Center(child: Text('Photo indisponible')),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class IncidentTile extends StatelessWidget {
  const IncidentTile({
    super.key,
    required this.incident,
    required this.now,
    required this.repository,
    required this.onTap,
  });

  final Incident incident;
  final DateTime now;
  final IncidentRepository repository;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final i = incident;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: i.photoUrl == null
                        ? ColoredBox(
                            color: missionOrange.withValues(alpha: 0.12),
                            child: Icon(i.type.icon, color: missionOrange),
                          )
                        : IncidentPhoto(
                            photoUrl: i.photoUrl!,
                            repository: repository,
                            fit: BoxFit.cover,
                            placeholder: ColoredBox(
                              color: missionOrange.withValues(alpha: 0.12),
                            ),
                            error: ColoredBox(
                              color: missionOrange.withValues(alpha: 0.12),
                              child: Icon(i.type.icon, color: missionOrange),
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i.type.label,
                        style: const TextStyle(
                          color: AppColors.navy,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        i.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.navy),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          formatIncidentDate(i.createdAt, now),
                          if (i.lockerId != null) 'Casier ${i.lockerId}',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                MissionBadge(
                  text: i.status.label.split(' ').first,
                  color: i.status.color,
                  icon: Icons.circle,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Column(
      children: [
        Icon(icon, size: 42, color: AppColors.muted),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.muted),
        ),
      ],
    ),
  );
}

/// Photo of an incident, from Firestore or Storage (see
/// [IncidentRepository.photo]).
class IncidentPhoto extends StatefulWidget {
  const IncidentPhoto({
    super.key,
    required this.photoUrl,
    required this.repository,
    required this.placeholder,
    required this.error,
    this.fit = BoxFit.cover,
  });

  final String photoUrl;
  final IncidentRepository repository;
  final Widget placeholder;
  final Widget error;
  final BoxFit fit;

  @override
  State<IncidentPhoto> createState() => _IncidentPhotoState();
}

class _IncidentPhotoState extends State<IncidentPhoto> {
  late final Future<ImageProvider> _image = widget.repository.photo(
    widget.photoUrl,
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ImageProvider>(
      future: _image,
      builder: (context, snapshot) {
        if (snapshot.hasError) return widget.error;
        final image = snapshot.data;
        if (image == null) return widget.placeholder;
        return Image(
          image: image,
          fit: widget.fit,
          errorBuilder: (_, _, _) => widget.error,
        );
      },
    );
  }
}

/// The AI's analysis saved with the incident.
class _AiSummary extends StatelessWidget {
  const _AiSummary({required this.ai});

  final Map<String, dynamic> ai;

  @override
  Widget build(BuildContext context) {
    final severity = ai['severity'] as String? ?? 'moyenne';
    final actions = [
      for (final a in ai['actions'] as List? ?? const [])
        if (a is String) a,
    ];
    final photoMatches = ai['photo_matches'];
    final photoSummary = ai['photo_summary'] as String? ?? '';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF7457E8).withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: Color(0xFF7457E8),
              ),
              const SizedBox(width: 6),
              const Text(
                'Analyse IA',
                style: TextStyle(
                  color: AppColors.navy,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                'Gravité : $severity',
                style: TextStyle(
                  color: severityColor(severity),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          for (final action in actions)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '•  $action',
                style: const TextStyle(color: AppColors.navy, fontSize: 13),
              ),
            ),
          if (photoMatches == false && photoSummary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Photo à vérifier : $photoSummary',
                style: const TextStyle(color: Color(0xFFB4561C), fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}
