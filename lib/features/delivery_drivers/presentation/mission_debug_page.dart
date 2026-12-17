import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/theme/app_theme.dart';
import '../../../database/firebase_connection.dart';
import '../data/mission_repository.dart';
import 'ai_settings_card.dart';
import '../data/place_search_service.dart';
import '../domain/tunisia.dart';
import '../models/mission.dart';

/// Hidden debug screen (long press on the dashboard title, debug builds
/// only): creates test missions for the signed-in user and moves them
/// through their statuses.
class MissionDebugPage extends StatefulWidget {
  const MissionDebugPage({super.key, this.repository});

  final MissionRepository? repository;

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const MissionDebugPage()));

  @override
  State<MissionDebugPage> createState() => _MissionDebugPageState();
}

class _MissionDebugPageState extends State<MissionDebugPage> {
  late final MissionRepository _repository =
      widget.repository ?? MissionRepository();
  final String? _uid = Firebase.apps.isEmpty
      ? null
      : FirebaseConnection.auth.currentUser?.uid;
  late final Stream<List<Mission>>? _missions = _uid == null
      ? null
      : _repository.streamMissionsForDriver(_uid, DateTime.now());
  bool _creating = false;

  final _places = PlaceSearchService();
  bool _firstLookup = true;

  /// Readable address of a test point. Nominatim allows one request per
  /// second, so lookups are spaced out.
  Future<String?> _describe(double lat, double lng) async {
    if (!_firstLookup) await Future<void>.delayed(const Duration(seconds: 1));
    _firstLookup = false;
    return (await _places.reverse(lat, lng))?.label;
  }

  Future<void> _create() async {
    _firstLookup = true;
    setState(() => _creating = true);
    try {
      // Around the driver when we know where they are, else Tunis.
      Position? here;
      try {
        here = await Geolocator.getLastKnownPosition();
      } catch (_) {
        here = null;
      }
      final inTunisia =
          here != null && Tunisia.contains(here.latitude, here.longitude);
      await _repository.createTestMissions(
        _uid!,
        centerLat: inTunisia ? here.latitude : 36.8065,
        centerLng: inTunisia ? here.longitude : 10.1815,
        describe: _describe,
      );
      _snack('4 missions de test créées pour aujourd’hui.');
    } on FirebaseException catch (error) {
      _snack('Échec : ${error.code}');
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _move(Mission mission, MissionStatus status) async {
    try {
      await _repository.updateStatus(
        mission.id,
        status,
        cancelReason: status == MissionStatus.annulee
            ? 'Annulée depuis l’écran de debug'
            : null,
      );
    } on InvalidMissionTransition catch (error) {
      _snack(error.toString());
    } on FirebaseException catch (error) {
      _snack('Échec : ${error.code}');
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final uid = _uid;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Debug · Missions'),
        backgroundColor: AppColors.canvas,
        surfaceTintColor: Colors.transparent,
      ),
      body: uid == null
          ? const Center(child: Text('Aucun utilisateur Firebase connecté.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SelectableText(
                  'UID : $uid',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                const SizedBox(height: 12),
                const AiSettingsCard(),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _creating ? null : _create,
                  icon: _creating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_task_rounded),
                  label: const Text('Créer 4 missions de test'),
                ),
                const SizedBox(height: 16),
                StreamBuilder<List<Mission>>(
                  stream: _missions,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Text(
                        'Lecture impossible : ${snapshot.error}',
                        style: const TextStyle(color: Colors.red),
                      );
                    }
                    final missions = snapshot.data;
                    if (missions == null) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (missions.isEmpty) {
                      return const Text('Aucune mission aujourd’hui.');
                    }
                    return Column(
                      children: [
                        for (final mission in missions)
                          _MissionTile(
                            mission: mission,
                            onMove: (status) => _move(mission, status),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
    );
  }
}

class _MissionTile extends StatelessWidget {
  const _MissionTile({required this.mission, required this.onMove});

  final Mission mission;
  final ValueChanged<MissionStatus> onMove;

  String _time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final next = MissionStatus.values
        .where((s) => s != MissionStatus.annulee && mission.status.canMoveTo(s))
        .firstOrNull;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${mission.type.label} · ${mission.residentName} '
              '(${mission.apartment})',
              style: const TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              '${_time(mission.timeWindowStart)}–${_time(mission.timeWindowEnd)}'
              ' · ${mission.lockerId} · priorité ${mission.priority.label}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Chip(
                  label: Text(mission.status.label),
                  visualDensity: VisualDensity.compact,
                ),
                const Spacer(),
                if (mission.status.canMoveTo(MissionStatus.annulee))
                  TextButton(
                    onPressed: () => onMove(MissionStatus.annulee),
                    child: const Text('Annuler'),
                  ),
                if (next != null)
                  FilledButton(
                    onPressed: () => onMove(next),
                    child: Text('→ ${next.label}'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
