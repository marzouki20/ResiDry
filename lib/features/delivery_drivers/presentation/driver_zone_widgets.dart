import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../data/driver_zone_repository.dart';
import '../domain/service_zone.dart';
import '../domain/zone_change_request.dart';
import '../domain/zone_insights.dart';
import '../domain/driver_onboarding_draft.dart';
import 'onboarding/widgets/zone_map.dart';
import 'onboarding/zone_picker_page.dart';

const _success = Color(0xFF2E9E6B);
const _warning = Color(0xFFE77B32);
const _danger = Color(0xFFE45858);

String _area(ServiceZone zone) =>
    [zone.delegation, zone.governorate].whereType<String>().join(' · ');

// =================================================================== Driver

/// The driver's service zone in their space, with a change request that an
/// administrator must approve. The current zone stays active meanwhile.
class DriverZoneCard extends StatefulWidget {
  const DriverZoneCard({
    super.key,
    this.repository = const DriverZoneRepository(),
  });

  final DriverZoneRepository repository;

  @override
  State<DriverZoneCard> createState() => _DriverZoneCardState();
}

class _DriverZoneCardState extends State<DriverZoneCard> {
  late final Stream<DriverZoneState> _state = widget.repository.watchMine();
  bool _sending = false;

  Future<void> _requestChange(DriverZoneState state) async {
    final request = state.request;
    final zone = await ZonePickerPage.open(
      context,
      initialZone: request != null && request.pending
          ? request.zone
          : state.zone,
      vehicle: state.vehicle,
    );
    if (zone == null || !mounted) return;
    if (zone == state.zone) {
      _snack('C’est déjà votre zone actuelle.');
      return;
    }
    setState(() => _sending = true);
    try {
      await widget.repository.requestChange(zone);
      _snack(
        'Demande envoyée. Votre zone actuelle reste active jusqu’à la '
        'validation par un administrateur.',
      );
    } on FirebaseException catch (error) {
      _snack(
        error.code == 'permission-denied'
            ? 'Demande refusée par Firebase (règles Firestore).'
            : 'Envoi impossible. Vérifiez votre connexion.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _cancel() async {
    try {
      await widget.repository.cancelRequest();
      _snack('Demande annulée.');
    } on FirebaseException {
      _snack('Annulation impossible. Vérifiez votre connexion.');
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.repository.available) {
      return const SizedBox.shrink();
    }
    return StreamBuilder<DriverZoneState>(
      stream: _state,
      builder: (context, snapshot) {
        final state = snapshot.data;
        if (state == null) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final zone = state.zone;
        final request = state.request;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Zone d’intervention',
                style: TextStyle(
                  color: AppColors.navy,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 10),
              if (zone == null)
                const Text(
                  'Aucune zone enregistrée.',
                  style: TextStyle(color: AppColors.muted),
                )
              else ...[
                ZonePreviewMap(zone: zone, height: 150),
                const SizedBox(height: 10),
                Text(
                  zone.label,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_area(zone).isNotEmpty)
                  Text(
                    _area(zone),
                    style: const TextStyle(color: AppColors.muted),
                  ),
                const SizedBox(height: 10),
                ZoneStatsRow(zone: zone, vehicle: state.vehicle),
              ],
              if (request != null) ...[
                const SizedBox(height: 12),
                _RequestBanner(request: request, onCancel: _cancel),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.navy,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _sending ? null : () => _requestChange(state),
                icon: _sending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.edit_location_alt_outlined),
                label: Text(
                  request != null && request.pending
                      ? 'Modifier ma demande'
                      : 'Demander un changement de zone',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RequestBanner extends StatelessWidget {
  const _RequestBanner({required this.request, required this.onCancel});

  final ZoneChangeRequest request;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final (color, icon, title) = switch (request.status) {
      ZoneChangeStatus.pending => (
        _warning,
        Icons.hourglass_top_rounded,
        'Changement en attente de validation',
      ),
      ZoneChangeStatus.approved => (
        _success,
        Icons.check_circle_rounded,
        'Changement de zone approuvé',
      ),
      ZoneChangeStatus.rejected => (
        _danger,
        Icons.cancel_rounded,
        'Changement de zone refusé',
      ),
    };
    final zone = request.zone;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(color: color, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Zone demandée : ${zone.label} · ${zone.radiusLabel}',
            style: const TextStyle(color: AppColors.navy),
          ),
          if (request.status == ZoneChangeStatus.rejected &&
              (request.reason ?? '').isNotEmpty)
            Text(
              'Motif : ${request.reason}',
              style: const TextStyle(color: AppColors.navy),
            ),
          if (request.pending)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onCancel,
                child: const Text('Annuler la demande'),
              ),
            ),
        ],
      ),
    );
  }
}

// ============================================================ Administrator

/// Pending zone changes, shown on the « Validation des livreurs » page.
/// Shows nothing when there is no request.
class AdminZoneChangesSection extends StatelessWidget {
  const AdminZoneChangesSection({
    super.key,
    this.repository = const DriverZoneRepository(),
  });

  final DriverZoneRepository repository;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: repository.pendingChanges(),
      builder: (context, snapshot) {
        final docs = snapshot.data ?? const [];
        if (docs.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Changements de zone (${docs.length})',
              style: const TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 10),
            for (final doc in docs)
              _ZoneChangeCard(
                uid: doc.id,
                data: doc.data(),
                repository: repository,
              ),
            const SizedBox(height: 18),
            const Text(
              'Nouveaux dossiers',
              style: TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 10),
          ],
        );
      },
    );
  }
}

class _ZoneChangeCard extends StatefulWidget {
  const _ZoneChangeCard({
    required this.uid,
    required this.data,
    required this.repository,
  });

  final String uid;
  final Map<String, dynamic> data;
  final DriverZoneRepository repository;

  @override
  State<_ZoneChangeCard> createState() => _ZoneChangeCardState();
}

class _ZoneChangeCardState extends State<_ZoneChangeCard> {
  bool _busy = false;

  Future<void> _decide(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      _snack(done);
    } on FirebaseException catch (error) {
      _snack(
        error.code == 'permission-denied'
            ? 'Action refusée par Firebase (règles Firestore).'
            : 'Action impossible. Vérifiez votre connexion.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Refuser le changement'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText:
                'Motif visible par le livreur, ex. : zone déjà couverte, '
                'rayon trop grand pour le véhicule…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _danger),
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Refuser'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null) return;
    await _decide(
      () => widget.repository.reject(
        widget.uid,
        reason.isEmpty ? 'Zone non validée.' : reason,
      ),
      'Changement refusé.',
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final state = DriverZoneState.fromDriverDoc(widget.data);
    final request = state.request!;
    final current = state.zone;
    final name = widget.data['full_name'] as String? ?? 'Livreur';
    final distance = current == null
        ? null
        : ServiceZone.distanceKm(
            current.latitude,
            current.longitude,
            request.zone.latitude,
            request.zone.longitude,
          );

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.navy,
                  child: Icon(
                    state.vehicle?.icon ?? Icons.person_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          color: AppColors.navy,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        [
                          state.vehicle?.label ?? '—',
                          if (distance != null)
                            'déplacement de ${distance.toStringAsFixed(1)} km',
                        ].join(' · '),
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _ZoneColumn(title: 'Actuelle', zone: current),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ZoneColumn(
                    title: 'Demandée',
                    zone: request.zone,
                    highlight: true,
                  ),
                ),
              ],
            ),
            if (ZoneInsightsAdvice.of(state.vehicle, request.zone)
                case final advice?) ...[
              const SizedBox(height: 10),
              Text(
                advice,
                style: const TextStyle(
                  color: _warning,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: _danger),
                    onPressed: _busy ? null : _reject,
                    child: const Text('Refuser'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: _success),
                    onPressed: _busy
                        ? null
                        : () => _decide(
                            () => widget.repository.approve(
                              widget.uid,
                              request.zone,
                            ),
                            'Nouvelle zone approuvée.',
                          ),
                    child: const Text('Approuver'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoneColumn extends StatelessWidget {
  const _ZoneColumn({
    required this.title,
    required this.zone,
    this.highlight = false,
  });

  final String title;
  final ServiceZone? zone;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final zone = this.zone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: highlight ? AppColors.cyan : AppColors.muted,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 6),
        if (zone == null)
          const Text('—', style: TextStyle(color: AppColors.muted))
        else ...[
          ZonePreviewMap(zone: zone, height: 110),
          const SizedBox(height: 6),
          Text(
            zone.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.navy,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            [
              zone.radiusLabel,
              if (zone.governorate != null) zone.governorate!,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ],
      ],
    );
  }
}

/// Radius advice for the admin, without the driver-facing wording.
class ZoneInsightsAdvice {
  ZoneInsightsAdvice._();

  static String? of(VehicleType? vehicle, ServiceZone zone) {
    if (vehicle == null) return null;
    final max = ZoneInsights.recommendedMaxRadiusKm[vehicle]!;
    return zone.radiusKm > max
        ? 'Rayon de ${zone.radiusLabel} : au-delà des '
              '${max.toStringAsFixed(0)} km conseillés en '
              '${vehicle.label.toLowerCase()}.'
        : null;
  }
}
