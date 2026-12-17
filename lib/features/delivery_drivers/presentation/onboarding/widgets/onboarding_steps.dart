import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/driver_onboarding_draft.dart';
import '../../../domain/service_zone.dart';
import '../../../data/driver_location_service.dart';
import '../../../domain/zone_insights.dart';
import '../zone_picker_page.dart';
import 'zone_map.dart';

const _titleStyle = TextStyle(
  fontSize: 22,
  fontWeight: FontWeight.w800,
  color: AppColors.navy,
);
const _bodyStyle = TextStyle(color: AppColors.muted, fontSize: 14, height: 1.4);

class StepScaffold extends StatelessWidget {
  const StepScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: _titleStyle),
              const SizedBox(height: 6),
              Text(subtitle, style: _bodyStyle),
              const SizedBox(height: 22),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Step 1

class VehicleStep extends StatelessWidget {
  const VehicleStep({
    super.key,
    required this.draft,
    required this.onVehicle,
    required this.onCapacity,
  });

  final DriverOnboardingDraft draft;
  final ValueChanged<VehicleType> onVehicle;
  final ValueChanged<double> onCapacity;

  @override
  Widget build(BuildContext context) {
    final vehicle = draft.vehicle;
    return StepScaffold(
      title: 'Votre véhicule',
      subtitle: 'Il sert à calculer vos tournées et le volume de linge que vous pouvez transporter.',
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.15,
          children: [
            for (final type in VehicleType.values)
              _VehicleTile(
                type: type,
                selected: type == vehicle,
                onTap: () => onVehicle(type),
              ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
          child: vehicle == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 22),
                  child: vehicle.capacityFromPapers
                      ? _CapacityInputCard(
                          key: ValueKey('capacity-${vehicle.id}'),
                          vehicle: vehicle,
                          capacityKg:
                              draft.capacityKg ?? vehicle.defaultCapacityKg,
                          onChanged: onCapacity,
                        )
                      : _CapacityCard(
                          vehicle: vehicle,
                          capacityKg:
                              draft.capacityKg ?? vehicle.defaultCapacityKg,
                          onChanged: onCapacity,
                        ),
                ),
        ),
      ],
    );
  }
}

class _VehicleTile extends StatelessWidget {
  const _VehicleTile({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final VehicleType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.cyan.withValues(alpha: 0.12)
                : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? AppColors.cyan : AppColors.line,
              width: selected ? 2 : 1,
            ),
          ),
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(
                    type.icon,
                    size: 32,
                    color: selected ? AppColors.navy : AppColors.muted,
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        type.label,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      Text(
                        type.capacityFromPapers
                            ? 'selon carte grise'
                            : 'jusqu’à ${type.maxCapacityKg.toStringAsFixed(0)} kg',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (selected)
                const Positioned(
                  top: 0,
                  right: 0,
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.cyan,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CapacityCard extends StatelessWidget {
  const _CapacityCard({
    required this.vehicle,
    required this.capacityKg,
    required this.onChanged,
  });

  final VehicleType vehicle;
  final double capacityKg;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final value = capacityKg.clamp(
      vehicle.minCapacityKg,
      vehicle.maxCapacityKg,
    );
    final step = vehicle.maxCapacityKg > 200 ? 10.0 : 5.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Capacité de chargement',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
              ),
              Text(
                '${value.toStringAsFixed(0)} kg',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.cyan,
                  fontSize: 18,
                ),
              ),
            ],
          ),
          Slider(
            value: value.toDouble(),
            min: vehicle.minCapacityKg,
            max: vehicle.maxCapacityKg,
            divisions: ((vehicle.maxCapacityKg - vehicle.minCapacityKg) / step)
                .round(),
            activeColor: AppColors.cyan,
            label: '${value.toStringAsFixed(0)} kg',
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Car and van: the driver types the load freely, from a logical minimum.
/// The maximum is checked against the carte grise at the next step.
class _CapacityInputCard extends StatefulWidget {
  const _CapacityInputCard({
    super.key,
    required this.vehicle,
    required this.capacityKg,
    required this.onChanged,
  });

  final VehicleType vehicle;
  final double capacityKg;
  final ValueChanged<double> onChanged;

  @override
  State<_CapacityInputCard> createState() => _CapacityInputCardState();
}

class _CapacityInputCardState extends State<_CapacityInputCard> {
  late final _controller = TextEditingController(
    text: widget.capacityKg.toStringAsFixed(0),
  );

  @override
  void didUpdateWidget(covariant _CapacityInputCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follow outside changes, such as « Ajuster à X kg » at the next step.
    final typed = double.tryParse(_controller.text);
    if (typed != widget.capacityKg) {
      _controller.text = widget.capacityKg.toStringAsFixed(0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _step => widget.vehicle == VehicleType.van ? 50 : 10;

  void _typed(String text) {
    setState(() {});
    widget.onChanged(double.tryParse(text) ?? 0);
  }

  void _bump(double delta) {
    final current = double.tryParse(_controller.text) ?? 0;
    final next = (current + delta)
        .clamp(widget.vehicle.minCapacityKg, widget.vehicle.maxCapacityKg)
        .toDouble();
    _controller.text = next.toStringAsFixed(0);
    _typed(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final vehicle = widget.vehicle;
    final error = vehicle.capacityError(double.tryParse(_controller.text));
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Capacité de chargement',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Le poids de linge que vous pouvez transporter en une tournée. '
            'Minimum ${vehicle.minCapacityKg.toStringAsFixed(0)} kg.',
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconButton.outlined(
                tooltip: 'Moins',
                onPressed: () => _bump(-_step),
                icon: const Icon(Icons.remove_rounded),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const ValueKey('capacity-input'),
                  controller: _controller,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  onChanged: _typed,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                    color: AppColors.navy,
                  ),
                  decoration: InputDecoration(
                    suffixText: 'kg',
                    errorText: error,
                    errorMaxLines: 2,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.outlined(
                tooltip: 'Plus',
                onPressed: () => _bump(_step),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_outlined, size: 16, color: AppColors.cyan),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Le maximum dépend de votre carte grise : PTAC − poids à vide '
                  '− 75 kg pour le conducteur. Il est vérifié à l’étape '
                  'suivante, puis pré-vérifié par l’IA et validé par un '
                  'administrateur.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Step 2

class ZoneStep extends StatelessWidget {
  const ZoneStep({
    super.key,
    required this.zone,
    required this.vehicle,
    required this.gpsState,
    required this.gpsMessage,
    required this.gpsIssue,
    required this.onActivateGps,
    required this.onOpenSettings,
    required this.onEdit,
  });

  final ServiceZone? zone;
  final VehicleType? vehicle;
  final GpsState gpsState;
  final String? gpsMessage;
  final LocationIssue? gpsIssue;
  final VoidCallback onActivateGps;
  final VoidCallback onOpenSettings;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final zone = this.zone;
    if (gpsState != GpsState.granted) {
      return StepScaffold(
        title: 'Activez votre localisation',
        subtitle:
            'ResiDry a besoin de votre position pour définir votre zone, '
            'vous proposer les missions proches et ouvrir les casiers.',
        children: [
          _LocationGateCard(
            state: gpsState,
            message: gpsMessage,
            issue: gpsIssue,
            onActivate: onActivateGps,
            onOpenSettings: onOpenSettings,
          ),
        ],
      );
    }
    return StepScaffold(
      title: 'Votre zone d’intervention',
      subtitle:
          'Choisissez une ville, une délégation ou un gouvernorat en '
          'Tunisie et un rayon. Vous recevrez les missions dont les casiers '
          'sont dans cette zone.',
      children: [
        const _Banner(
          icon: Icons.verified_rounded,
          color: Color(0xFF2E9E6B),
          text: 'Localisation activée',
        ),
        const SizedBox(height: 12),
        if (zone == null)
          _EmptyZoneCard(onTap: onEdit)
        else ...[
          ZonePreviewMap(zone: zone, height: 220),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.location_on_rounded,
                      color: AppColors.coral,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            zone.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.navy,
                            ),
                          ),
                          Text(
                            [
                                  zone.delegation,
                                  if (zone.governorate != null)
                                    'Gouvernorat de ${zone.governorate}',
                                ]
                                .whereType<String>()
                                .join(' · ')
                                .ifEmpty('Tunisie'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: onEdit,
                      child: const Text('Modifier'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ZoneStatsRow(zone: zone, vehicle: vehicle),
                if (ZoneInsights.radiusAdvice(vehicle, zone.radiusKm)
                    case final advice?) ...[
                  const SizedBox(height: 10),
                  _Banner(
                    icon: Icons.info_outline_rounded,
                    color: const Color(0xFFE77B32),
                    text: advice,
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        const _ZoneTips(),
      ],
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

/// First screen of the zone step: location must be on before the map.
class _LocationGateCard extends StatelessWidget {
  const _LocationGateCard({
    required this.state,
    required this.message,
    required this.issue,
    required this.onActivate,
    required this.onOpenSettings,
  });

  final GpsState state;
  final String? message;
  final LocationIssue? issue;
  final VoidCallback onActivate;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final checking = state == GpsState.checking;
    final failed = state == GpsState.failed;
    const danger = Color(0xFFE45858);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: (failed ? danger : AppColors.cyan).withValues(
                  alpha: 0.12,
                ),
              ),
              child: Icon(
                failed ? Icons.location_off_rounded : Icons.my_location_rounded,
                size: 40,
                color: failed ? danger : AppColors.cyan,
              ),
            ),
          ),
          const SizedBox(height: 18),
          const _GateReason(
            icon: Icons.map_outlined,
            text: 'Définir une zone autour de vous, en Tunisie',
          ),
          const _GateReason(
            icon: Icons.local_shipping_outlined,
            text: 'Recevoir les missions les plus proches',
          ),
          const _GateReason(
            icon: Icons.lock_open_rounded,
            text: 'Ouvrir les casiers une fois sur place',
          ),
          const _GateReason(
            icon: Icons.privacy_tip_outlined,
            text:
                'Votre position n’est utilisée que pendant vos livraisons '
                'et n’est jamais partagée avec les clients.',
          ),
          if (failed && message != null) ...[
            const SizedBox(height: 10),
            _Banner(
              icon: Icons.error_outline_rounded,
              color: danger,
              text: message!,
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.navy,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: checking ? null : onActivate,
            icon: checking
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.near_me_rounded),
            label: Text(
              checking
                  ? 'Recherche de votre position…'
                  : failed
                  ? 'Réessayer'
                  : 'Activer la localisation',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          if (failed &&
              (issue == LocationIssue.deniedForever ||
                  issue == LocationIssue.serviceDisabled)) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.navy,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: onOpenSettings,
              icon: const Icon(Icons.settings_rounded),
              label: const Text('Ouvrir les réglages'),
            ),
          ],
        ],
      ),
    );
  }
}

class _GateReason extends StatelessWidget {
  const _GateReason({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.cyan),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: AppColors.navy, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoneTips extends StatelessWidget {
  const _ZoneTips();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cyan.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Bon à savoir',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
          SizedBox(height: 8),
          _GateReason(
            icon: Icons.flag_outlined,
            text: 'Les livraisons se font uniquement en Tunisie.',
          ),
          _GateReason(
            icon: Icons.tune_rounded,
            text:
                'Un rayon adapté à votre véhicule vous donne plus de missions '
                'rentables et moins de trajets à vide.',
          ),
          _GateReason(
            icon: Icons.edit_location_alt_outlined,
            text: 'Vous pourrez modifier votre zone à tout moment.',
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyZoneCard extends StatelessWidget {
  const _EmptyZoneCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 220,
        decoration: BoxDecoration(
          color: AppColors.cyan.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.cyan.withValues(alpha: 0.5)),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.travel_explore_rounded, size: 48, color: AppColors.cyan),
            SizedBox(height: 12),
            Text(
              'Choisir ma zone sur la carte',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
                fontSize: 16,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Recherche par ville, délégation ou position actuelle',
              style: TextStyle(color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Step 3

enum GpsState { idle, checking, granted, failed }

class ActivationStep extends StatelessWidget {
  const ActivationStep({
    super.key,
    required this.userName,
    required this.draft,
    required this.gpsState,
    required this.gpsMessage,
    required this.onActivateGps,
    required this.onOpenSettings,
    required this.onEditStep,
  });

  final String userName;
  final DriverOnboardingDraft draft;
  final GpsState gpsState;
  final String? gpsMessage;
  final VoidCallback onActivateGps;
  final VoidCallback onOpenSettings;
  final ValueChanged<int> onEditStep;

  @override
  Widget build(BuildContext context) {
    final vehicle = draft.vehicle;
    final zone = draft.zone;
    return StepScaffold(
      title: 'Récapitulatif et envoi',
      subtitle: 'Vérifiez votre dossier. La localisation est obligatoire pour recevoir des missions et ouvrir les casiers. Votre compte sera activé après validation de vos documents.',
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            children: [
              _SummaryRow(
                icon: Icons.person_rounded,
                label: 'Livreur',
                value: userName,
              ),
              const Divider(height: 1),
              _SummaryRow(
                icon: vehicle?.icon ?? Icons.directions_car_rounded,
                label: 'Véhicule',
                value: vehicle == null
                    ? '—'
                    : '${vehicle.label} · ${draft.capacityKg?.toStringAsFixed(0)} kg',
                onEdit: () => onEditStep(0),
              ),
              const Divider(height: 1),
              _SummaryRow(
                icon: Icons.folder_shared_outlined,
                label: 'Documents',
                value:
                    '${draft.requiredPhotos.length} photo(s) · vérification par notre équipe',
                onEdit: () => onEditStep(1),
              ),
              const Divider(height: 1),
              _SummaryRow(
                icon: Icons.location_on_rounded,
                label: 'Zone',
                value: zone == null
                    ? '—'
                    : '${zone.label} · ${zone.radiusLabel}',
                onEdit: () => onEditStep(2),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: _GpsCard(
            key: ValueKey(gpsState),
            state: gpsState,
            message: gpsMessage,
            onActivate: onActivateGps,
            onOpenSettings: onOpenSettings,
          ),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.label,
    required this.value,
    this.onEdit,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: AppColors.cyan),
      title: Text(
        label,
        style: const TextStyle(color: AppColors.muted, fontSize: 12),
      ),
      subtitle: Text(
        value,
        style: const TextStyle(
          color: AppColors.navy,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
      trailing: onEdit == null
          ? null
          : IconButton(
              tooltip: 'Modifier $label',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: onEdit,
            ),
    );
  }
}

class _GpsCard extends StatelessWidget {
  const _GpsCard({
    super.key,
    required this.state,
    required this.message,
    required this.onActivate,
    required this.onOpenSettings,
  });

  final GpsState state;
  final String? message;
  final VoidCallback onActivate;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    if (state == GpsState.granted) {
      return _banner(
        color: Colors.green,
        icon: Icons.check_circle_rounded,
        text: message ?? 'Localisation activée.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state == GpsState.failed && message != null) ...[
          _banner(
            color: Colors.orange.shade800,
            icon: Icons.error_outline_rounded,
            text: message!,
          ),
          const SizedBox(height: 10),
        ],
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.cyan,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: state == GpsState.checking ? null : onActivate,
          icon: state == GpsState.checking
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.gps_fixed_rounded),
          label: Text(
            state == GpsState.checking
                ? 'Localisation en cours…'
                : 'Activer la localisation',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
        ),
        if (state == GpsState.failed)
          TextButton(
            onPressed: onOpenSettings,
            child: const Text('Ouvrir les réglages'),
          ),
      ],
    );
  }

  Widget _banner({
    required Color color,
    required IconData icon,
    required String text,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
