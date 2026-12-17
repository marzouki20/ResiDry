import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../casiers/presentation/widgets/casier_components.dart';
import '../../data/driver_live_data.dart';
import '../../domain/driver_insights.dart';

/// Notifications built from the driver's real data: missions to accept
/// or late, papers about to expire, administrator decisions and the
/// contract. Tapping one about a mission opens it.
class DriverNotificationsView extends StatelessWidget {
  const DriverNotificationsView({
    super.key,
    required this.data,
    this.onOpenMission,
    this.clock,
  });

  final DriverLiveData data;
  final ValueChanged<String>? onOpenMission;
  final DateTime Function()? clock;

  static (IconData, Color) style(NoticeKind kind) => switch (kind) {
    NoticeKind.mission => (Icons.assignment_ind_outlined, AppColors.cyan),
    NoticeKind.late => (Icons.alarm_rounded, const Color(0xFFE45858)),
    NoticeKind.document => (
      Icons.description_outlined,
      const Color(0xFFE77B32),
    ),
    NoticeKind.zone => (Icons.map_outlined, const Color(0xFF7C3AED)),
    NoticeKind.incident => (
      Icons.report_problem_outlined,
      const Color(0xFFE77B32),
    ),
    NoticeKind.contract => (Icons.draw_outlined, AppColors.navy),
    NoticeKind.account => (Icons.verified_outlined, const Color(0xFF16A34A)),
  };

  String _ago(DateTime t, DateTime now) {
    final d = now.difference(t);
    if (d.isNegative) {
      final m = -d.inMinutes;
      return m < 60 ? 'dans $m min' : 'à venir';
    }
    if (d.inMinutes < 1) return 'à l’instant';
    if (d.inMinutes < 60) return 'il y a ${d.inMinutes} min';
    if (d.inHours < 24) return 'il y a ${d.inHours} h';
    return '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final now = clock?.call() ?? DateTime.now();
        final notices = data.notices;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            const PageHeading(
              title: 'Notifications',
              subtitle: 'Missions, documents et décisions de l’équipe ResiDry.',
            ),
            const SizedBox(height: 16),
            if (data.error != null)
              Text(
                data.error!,
                style: const TextStyle(color: Color(0xFFE45858)),
              )
            else if (!data.loaded)
              const Center(child: CircularProgressIndicator())
            else if (notices.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Column(
                  children: [
                    Icon(
                      Icons.notifications_off_outlined,
                      size: 48,
                      color: AppColors.muted,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Aucune notification pour le moment.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              )
            else
              for (final n in notices)
                _NoticeTile(
                  notice: n,
                  time: _ago(n.time, now),
                  onTap: n.missionId != null && onOpenMission != null
                      ? () => onOpenMission!(n.missionId!)
                      : null,
                ),
          ],
        );
      },
    );
  }
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile({required this.notice, required this.time, this.onTap});

  final DriverNotice notice;
  final String time;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = DriverNotificationsView.style(notice.kind);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: notice.important
              ? color.withValues(alpha: 0.5)
              : AppColors.line,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      notice.title,
                      style: const TextStyle(
                        color: AppColors.navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      notice.body,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      time,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
