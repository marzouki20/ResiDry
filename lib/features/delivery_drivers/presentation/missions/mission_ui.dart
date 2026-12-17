import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../models/mission.dart';

const missionOrange = Color(0xFFE77B32);
const missionDanger = Color(0xFFE45858);
const missionSuccess = Color(0xFF2E9E6B);

String formatHm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

const _weekdays = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];
const _months = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.',
];

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// « Aujourd’hui », « Demain » or « lundi 21 déc. ».
String formatDay(DateTime day, DateTime now) {
  final diff = dateOnly(day).difference(dateOnly(now)).inDays;
  if (diff == 0) return 'Aujourd’hui';
  if (diff == 1) return 'Demain';
  if (diff == -1) return 'Hier';
  return '${_weekdays[day.weekday - 1]} ${day.day} ${_months[day.month - 1]}';
}

/// What the driver does next, for each status.
extension MissionStatusUi on MissionStatus {
  /// The status the main action moves to, or null when finished.
  MissionStatus? get next => switch (this) {
    MissionStatus.assignee => MissionStatus.acceptee,
    MissionStatus.acceptee => MissionStatus.enRoute,
    MissionStatus.enRoute => MissionStatus.arrivee,
    MissionStatus.arrivee => MissionStatus.terminee,
    _ => null,
  };

  /// Accepter → Démarrer → Je suis arrivé → Terminer.
  String? get actionLabel => switch (this) {
    MissionStatus.assignee => 'Accepter',
    MissionStatus.acceptee => 'Démarrer',
    MissionStatus.enRoute => 'Je suis arrivé',
    MissionStatus.arrivee => 'Terminer',
    _ => null,
  };

  IconData get icon => switch (this) {
    MissionStatus.assignee => Icons.inbox_rounded,
    MissionStatus.acceptee => Icons.thumb_up_alt_outlined,
    MissionStatus.enRoute => Icons.directions_bike_rounded,
    MissionStatus.arrivee => Icons.place_rounded,
    MissionStatus.terminee => Icons.task_alt_rounded,
    MissionStatus.annulee => Icons.cancel_outlined,
  };

  Color get color => switch (this) {
    MissionStatus.assignee => missionOrange,
    MissionStatus.acceptee => AppColors.cyan,
    MissionStatus.enRoute => AppColors.navy,
    MissionStatus.arrivee => AppColors.navy,
    MissionStatus.terminee => missionSuccess,
    MissionStatus.annulee => AppColors.muted,
  };

  bool get isActive =>
      this == MissionStatus.enRoute || this == MissionStatus.arrivee;
}

extension MissionUi on Mission {
  bool isLate(DateTime now) => !status.isFinal && now.isAfter(timeWindowEnd);

  /// When the mission ended (finished or cancelled).
  DateTime get endedAt => completedAt ?? cancelledAt ?? timeWindowEnd;

  IconData get typeIcon => type == MissionType.collecte
      ? Icons.shopping_bag_outlined
      : Icons.inventory_2_outlined;

  Color get typeColor =>
      type == MissionType.collecte ? missionOrange : AppColors.cyan;
}

/// Counts for the dashboard.
class MissionCounts {
  MissionCounts(List<Mission> missions)
    : total = missions.where((m) => m.status != MissionStatus.annulee).length,
      toDo = missions
          .where(
            (m) =>
                m.status == MissionStatus.assignee ||
                m.status == MissionStatus.acceptee,
          )
          .length,
      inProgress = missions.where((m) => m.status.isActive).length,
      done = missions.where((m) => m.status == MissionStatus.terminee).length;

  final int total;
  final int toDo;
  final int inProgress;
  final int done;
}

class MissionBadge extends StatelessWidget {
  const MissionBadge({
    super.key,
    required this.text,
    required this.color,
    required this.icon,
  });

  final String text;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact mission row: tap to open the detail.
class MissionTile extends StatelessWidget {
  const MissionTile({
    super.key,
    required this.mission,
    required this.now,
    required this.onTap,
    this.showDay = false,
  });

  final Mission mission;
  final DateTime now;
  final VoidCallback onTap;

  /// Show the day before the time window (upcoming and finished lists).
  final bool showDay;

  @override
  Widget build(BuildContext context) {
    final m = mission;
    final late = m.isLate(now);
    final window =
        '${formatHm(m.timeWindowStart)} – ${formatHm(m.timeWindowEnd)}';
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
              border: Border.all(
                color: m.status.isActive ? AppColors.cyan : AppColors.line,
                width: m.status.isActive ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: m.typeColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(m.typeIcon, color: m.typeColor, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${m.type.label} · ${m.residentName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.navy,
                          fontWeight: FontWeight.w800,
                          decoration: m.status == MissionStatus.annulee
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Appt ${m.apartment} · Casier ${m.lockerId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (showDay)
                            MissionBadge(
                              text: formatDay(m.timeWindowStart, now),
                              color: AppColors.navy,
                              icon: Icons.calendar_today_rounded,
                            ),
                          MissionBadge(
                            text: window,
                            color: late ? missionDanger : AppColors.navy,
                            icon: Icons.schedule_rounded,
                          ),
                          if (late)
                            const MissionBadge(
                              text: 'En retard',
                              color: missionDanger,
                              icon: Icons.warning_amber_rounded,
                            ),
                          if (m.priority != MissionPriority.normale)
                            MissionBadge(
                              text: m.priority.label,
                              color: m.priority == MissionPriority.urgente
                                  ? missionDanger
                                  : missionOrange,
                              icon: Icons.flag_rounded,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MissionBadge(
                      text: m.status.label,
                      color: m.status.color,
                      icon: m.status.icon,
                    ),
                    const SizedBox(height: 10),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.muted,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
