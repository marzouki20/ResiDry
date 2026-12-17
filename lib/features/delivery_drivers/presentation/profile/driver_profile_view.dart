import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../casiers/presentation/widgets/casier_components.dart';
import '../../data/driver_live_data.dart';
import '../../domain/driver_documents.dart';
import '../../domain/driver_insights.dart';
import '../../domain/driver_onboarding_draft.dart';
import '../driver_zone_widgets.dart';

const _danger = Color(0xFFE45858);
const _warning = Color(0xFFE77B32);
const _success = Color(0xFF16A34A);

/// « Mon profil » built from the driver's real file: identity, the vehicle
/// approved at onboarding, the zone, measured figures and the validity of
/// the papers.
class DriverProfileView extends StatelessWidget {
  const DriverProfileView({
    super.key,
    required this.data,
    required this.fallbackName,
    this.showZoneCard = true,
    this.onOpenContract,
    required this.onLogout,
    this.clock,
  });

  final DriverLiveData data;
  final String fallbackName;
  final bool showZoneCard;
  final VoidCallback? onOpenContract;
  final VoidCallback onLogout;
  final DateTime Function()? clock;

  static String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final now = clock?.call() ?? DateTime.now();
        final d = data.driver;
        final name = (d?['full_name'] as String?)?.trim().isNotEmpty == true
            ? (d!['full_name'] as String).trim()
            : fallbackName;
        final vehicle = VehicleType.fromId(d?['vehicle_type'] as String?);
        final details = VehicleDetails.fromJson(d?['vehicle_details']);
        final capacity = (d?['capacity_kg'] as num?)?.round();
        final stats = data.stats;
        final active = d?['status'] == 'active';
        final contract = d?['contract'];
        final signed = contract is Map && contract['status'] == 'signed';

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            const PageHeading(
              title: 'Mon profil livreur',
              subtitle: 'Informations professionnelles et zone de service.',
            ),
            if (data.error != null) ...[
              const SizedBox(height: 12),
              Text(data.error!, style: const TextStyle(color: _danger)),
            ],
            const SizedBox(height: 20),
            CircleAvatar(
              radius: 38,
              backgroundColor: AppColors.navy,
              child: Icon(
                vehicle?.icon ?? Icons.local_shipping_rounded,
                color: Colors.white,
                size: 36,
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                name,
                style: const TextStyle(
                  color: AppColors.navy,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Center(
              child: Text(
                'Livreur ResiDry · LIV-${data.uid.substring(0, data.uid.length < 6 ? data.uid.length : 6).toUpperCase()}',
                style: const TextStyle(color: AppColors.muted),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: StatusPill(
                !data.loaded
                    ? 'Chargement…'
                    : active
                    ? 'Compte actif'
                    : 'En attente de validation',
                color: active ? _success : _warning,
              ),
            ),
            const SizedBox(height: 20),
            if (d?['email'] != null) ...[
              DetailTile(
                label: 'E-mail',
                value: d!['email'] as String,
                icon: Icons.mail_outline_rounded,
              ),
              const SizedBox(height: 10),
            ],
            DetailTile(
              label: 'Téléphone',
              value: data.phone ?? 'Non renseigné',
              icon: Icons.phone_iphone_rounded,
            ),
            const SizedBox(height: 10),
            DetailTile(
              key: const ValueKey('profile-vehicle'),
              label: 'Véhicule',
              value: vehicle == null
                  ? 'Non renseigné'
                  : [
                      vehicle.label,
                      if (details.plate != null && details.plate!.isNotEmpty)
                        details.plate!,
                      if (capacity != null) '$capacity kg',
                    ].join(' · '),
              icon: vehicle?.icon ?? Icons.local_shipping_outlined,
            ),
            const SizedBox(height: 10),
            if (showZoneCard) ...[
              const DriverZoneCard(),
              const SizedBox(height: 18),
            ],
            const Text(
              'Mon activité',
              style: TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _Stat(
                  key: const ValueKey('stat-completed'),
                  value: '${stats.completed}',
                  label: 'missions\nterminées',
                  icon: Icons.task_alt_rounded,
                ),
                const SizedBox(width: 10),
                _Stat(
                  key: const ValueKey('stat-punctuality'),
                  value: stats.punctuality == null
                      ? '—'
                      : '${(stats.punctuality! * 100).round()} %',
                  label: 'à l’heure',
                  icon: Icons.schedule_rounded,
                ),
                const SizedBox(width: 10),
                _Stat(
                  value: '${stats.incidents}',
                  label: 'incidents\nsignalés',
                  icon: Icons.report_problem_outlined,
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Ponctualité : part des missions terminées avant la fin de leur '
              'créneau. Les missions de test ne comptent pas.',
              style: TextStyle(color: AppColors.muted, fontSize: 11.5),
            ),
            if (DocumentValidity.fromDriverDoc(d).isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text(
                'Validité de mes documents',
                style: TextStyle(
                  color: AppColors.navy,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 10),
              for (final doc in DocumentValidity.fromDriverDoc(d))
                _DocumentRow(
                  doc: doc,
                  days: doc.daysLeft(now),
                  date: doc.expiry == null ? null : _date(doc.expiry!),
                ),
            ],
            const SizedBox(height: 24),
            if (onOpenContract != null) ...[
              OutlinedButton.icon(
                key: const ValueKey('open-contract'),
                onPressed: onOpenContract,
                icon: Icon(
                  signed ? Icons.verified_outlined : Icons.draw_outlined,
                  color: AppColors.navy,
                ),
                label: Text(
                  signed ? 'Mon contrat (signé)' : 'Mon contrat',
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  side: const BorderSide(color: AppColors.line),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            OutlinedButton.icon(
              onPressed: onLogout,
              icon: const Icon(Icons.logout_rounded, color: Colors.red),
              label: const Text(
                'Se déconnecter',
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                side: const BorderSide(color: Colors.red),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
  });

  final String value;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          children: [
            Icon(icon, color: AppColors.cyan, size: 20),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w900,
                fontSize: 18,
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _DocumentRow extends StatelessWidget {
  const _DocumentRow({required this.doc, required this.days, this.date});

  final DocumentValidity doc;
  final int? days;
  final String? date;

  @override
  Widget build(BuildContext context) {
    final (color, text) = switch (days) {
      null => (AppColors.muted, 'Date non renseignée'),
      < 0 => (_danger, 'Expiré le $date'),
      <= 30 => (_warning, 'Expire le $date (dans $days j)'),
      _ => (_success, 'Valable jusqu’au $date'),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          Icon(Icons.description_outlined, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              doc.label,
              style: const TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
