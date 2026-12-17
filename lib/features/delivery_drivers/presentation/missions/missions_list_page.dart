import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/mission_repository.dart';
import '../../models/mission.dart';
import 'mission_detail_page.dart';
import 'mission_ui.dart';

/// Which missions each tab shows.
enum MissionTab {
  today('Aujourd’hui'),
  upcoming('À venir'),
  done('Terminées');

  const MissionTab(this.label);
  final String label;

  /// Today: open missions of today, plus late ones left from earlier
  /// days. Upcoming: open missions from tomorrow. Done: finished or
  /// cancelled, latest first.
  List<Mission> select(List<Mission> missions, DateTime now) {
    final tomorrow = dateOnly(now).add(const Duration(days: 1));
    return switch (this) {
      MissionTab.today =>
        missions
            .where(
              (m) => !m.status.isFinal && m.timeWindowStart.isBefore(tomorrow),
            )
            .toList()
          ..sort(_activeFirst),
      MissionTab.upcoming =>
        missions
            .where(
              (m) => !m.status.isFinal && !m.timeWindowStart.isBefore(tomorrow),
            )
            .toList(),
      MissionTab.done =>
        missions.where((m) => m.status.isFinal).toList()
          ..sort((a, b) => b.endedAt.compareTo(a.endedAt)),
    };
  }

  static int _activeFirst(Mission a, Mission b) {
    if (a.status.isActive != b.status.isActive) {
      return a.status.isActive ? -1 : 1;
    }
    return a.timeWindowStart.compareTo(b.timeWindowStart);
  }
}

/// « Mes livraisons »: the driver's missions in three tabs. A tap opens
/// the detail, where the driver moves the mission forward.
class MissionsListPage extends StatefulWidget {
  const MissionsListPage({
    super.key,
    required this.uid,
    required this.repository,
    this.onOpenLocker,
    this.clock = DateTime.now,
  });

  final String uid;
  final MissionRepository repository;
  final ValueChanged<String>? onOpenLocker;
  final DateTime Function() clock;

  @override
  State<MissionsListPage> createState() => _MissionsListPageState();
}

class _MissionsListPageState extends State<MissionsListPage> {
  late final Stream<List<Mission>> _missions = widget.repository
      .streamAllMissionsForDriver(widget.uid);

  void _open(Mission mission) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MissionDetailPage(
          missionId: mission.id,
          repository: widget.repository,
          onOpenLocker: widget.onOpenLocker,
          clock: widget.clock,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Mission>>(
      stream: _missions,
      builder: (context, snapshot) {
        final now = widget.clock();
        final all = snapshot.data ?? const <Mission>[];
        final tabs = {
          for (final tab in MissionTab.values) tab: tab.select(all, now),
        };
        return DefaultTabController(
          length: MissionTab.values.length,
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.line),
                ),
                child: TabBar(
                  dividerColor: Colors.transparent,
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicator: BoxDecoration(
                    color: AppColors.navy,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  labelColor: Colors.white,
                  unselectedLabelColor: AppColors.navy,
                  labelStyle: const TextStyle(fontWeight: FontWeight.w700),
                  labelPadding: EdgeInsets.zero,
                  tabs: [
                    for (final tab in MissionTab.values)
                      Tab(
                        height: 38,
                        text: snapshot.hasData && tab != MissionTab.done
                            ? '${tab.label} (${tabs[tab]!.length})'
                            : tab.label,
                      ),
                  ],
                ),
              ),
              Expanded(
                child: snapshot.hasError
                    ? _Message(
                        icon: Icons.lock_outline_rounded,
                        text:
                            snapshot.error is FirebaseException &&
                                (snapshot.error as FirebaseException).code ==
                                    'permission-denied'
                            ? 'Lecture refusée par Firebase. Publiez les '
                                  'règles Firestore (missions).'
                            : 'Impossible de charger vos missions.',
                      )
                    : !snapshot.hasData
                    ? const Center(child: CircularProgressIndicator())
                    : TabBarView(
                        children: [
                          for (final tab in MissionTab.values)
                            _TabList(
                              tab: tab,
                              missions: tabs[tab]!,
                              now: now,
                              onOpen: _open,
                            ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TabList extends StatelessWidget {
  const _TabList({
    required this.tab,
    required this.missions,
    required this.now,
    required this.onOpen,
  });

  final MissionTab tab;
  final List<Mission> missions;
  final DateTime now;
  final ValueChanged<Mission> onOpen;

  @override
  Widget build(BuildContext context) {
    if (missions.isEmpty) {
      return _Message(
        icon: switch (tab) {
          MissionTab.today => Icons.event_available_rounded,
          MissionTab.upcoming => Icons.upcoming_outlined,
          MissionTab.done => Icons.history_rounded,
        },
        text: switch (tab) {
          MissionTab.today => 'Aucune mission à faire aujourd’hui.',
          MissionTab.upcoming =>
            'Aucune mission prévue pour les prochains jours.',
          MissionTab.done => 'Aucune mission terminée pour le moment.',
        },
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        for (final mission in missions)
          MissionTile(
            mission: mission,
            now: now,
            showDay:
                tab != MissionTab.today ||
                dateOnly(mission.timeWindowStart) != dateOnly(now),
            onTap: () => onOpen(mission),
          ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
      ),
    );
  }
}
