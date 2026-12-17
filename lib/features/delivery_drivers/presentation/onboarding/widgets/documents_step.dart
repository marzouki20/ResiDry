import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../data/ai_assistant_service.dart';
import '../../../domain/driver_documents.dart';
import '../../../domain/driver_onboarding_draft.dart';
import '../../../domain/driver_verification.dart';
import '../../../domain/registration_precheck.dart';
import '../driver_onboarding_controller.dart';
import 'onboarding_steps.dart';

const _danger = Color(0xFFE45858);
const _warning = Color(0xFFE77B32);
const _success = Color(0xFF16A34A);

/// Step 2: identity and vehicle papers.
///
/// The driver photographs each required document and enters the values an
/// administrator will check (plate, licence category, validity dates,
/// carte grise weights). The declared load is checked live against the
/// carte grise payload.
class DocumentsStep extends StatefulWidget {
  const DocumentsStep({
    super.key,
    required this.controller,
    required this.onPick,
    required this.onShowExamples,
    this.ai,
  });

  final DriverOnboardingController controller;

  /// The AI used for the carte grise pre-check (n8n + Gemini).
  final AiAssistantService? ai;
  final void Function(DocumentKind kind, DocumentSide side) onPick;
  final VoidCallback onShowExamples;

  @override
  State<DocumentsStep> createState() => _DocumentsStepState();
}

class _DocumentsStepState extends State<DocumentsStep> {
  late final _plate = TextEditingController(
    text: widget.controller.draft.details.plate ?? '',
  );
  late final _ptac = TextEditingController(
    text: widget.controller.draft.details.ptacKg?.toString() ?? '',
  );
  late final _empty = TextEditingController(
    text: widget.controller.draft.details.emptyWeightKg?.toString() ?? '',
  );

  @override
  void dispose() {
    _plate.dispose();
    _ptac.dispose();
    _empty.dispose();
    super.dispose();
  }

  late final AiAssistantService _ai = widget.ai ?? AiAssistantService();

  DriverOnboardingController get _c => widget.controller;

  /// Puts the weights read by the AI in the form fields too.
  void _applyReadWeights() {
    _c.applyPrecheckWeights();
    _ptac.text = _details.ptacKg?.toString() ?? '';
    _empty.text = _details.emptyWeightKg?.toString() ?? '';
  }

  VehicleDetails get _details => _c.draft.details;

  @override
  Widget build(BuildContext context) {
    final draft = _c.draft;
    final vehicle = draft.vehicle;
    final report = _c.compliance;
    final rejections = _c.rejections;
    final kinds = DocumentKind.requiredFor(vehicle);

    return StepScaffold(
      title: 'Vos documents',
      subtitle:
          'Comme pour toute plateforme de livraison, votre compte est activé '
          'après vérification de vos papiers par notre équipe.',
      children: [
        if (rejections.isNotEmpty) ...[
          _RejectionBanner(
            note: _c.verification.note,
            count: rejections.length,
          ),
          const SizedBox(height: 14),
        ],
        _GuidelinesCard(
          ready: _c.readyPhotoCount,
          total: draft.requiredPhotos.length,
          onShowExamples: widget.onShowExamples,
        ),
        for (final kind in kinds) ...[
          const SizedBox(height: 14),
          _DocumentCard(
            kind: kind,
            controller: _c,
            rejections: rejections,
            onPick: widget.onPick,
          ),
        ],
        if (vehicle != null && VehicleCompliance.needsPapers(vehicle)) ...[
          const SizedBox(height: 22),
          _sectionTitle('Informations de vos papiers'),
          const SizedBox(height: 4),
          const Text(
            'Recopiez-les exactement : elles seront comparées aux photos.',
            style: TextStyle(color: AppColors.muted, fontSize: 13),
          ),
          if (rejections[DriverVerification.detailsKey] case final reason?) ...[
            const SizedBox(height: 10),
            _InlineMessage(text: reason, color: _danger),
          ],
          const SizedBox(height: 12),
          _detailsForm(vehicle, report),
        ],
        if (vehicle != null && report != null) ...[
          const SizedBox(height: 22),
          _sectionTitle('Contrôle de la charge'),
          const SizedBox(height: 10),
          _LoadCheckCard(
            vehicle: vehicle,
            capacityKg: draft.capacityKg ?? vehicle.defaultCapacityKg,
            details: _details,
            report: report,
            onAdjust: _c.applyMaxCapacity,
          ),
          if (VehicleCompliance.needsWeights(vehicle)) ...[
            const SizedBox(height: 22),
            _sectionTitle('Pré-vérification par l’IA'),
            const SizedBox(height: 10),
            _PrecheckCard(
              controller: _c,
              onRun: () => _c.runPrecheck(_ai),
              onApplyWeights: _applyReadWeights,
            ),
          ],
        ],
      ],
    );
  }

  Widget _detailsForm(VehicleType vehicle, ComplianceReport? report) {
    String? error(String field) {
      final issues = report?.forField(field) ?? const [];
      return issues.isEmpty ? null : issues.first.message;
    }

    bool isWarning(String field) {
      final issues = report?.forField(field) ?? const [];
      return issues.isNotEmpty && !issues.first.blocking;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _textField(
            controller: _plate,
            label: 'Immatriculation',
            hint: 'Ex. 245 TU 1234',
            icon: Icons.pin_outlined,
            error: error('plate'),
            warning: isWarning('plate'),
            onChanged: (value) =>
                _c.setDetails(_details.copyWith(plate: value.trim())),
          ),
          const SizedBox(height: 16),
          const Text(
            'Catégorie du permis',
            style: TextStyle(
              color: AppColors.navy,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in LicenceCategory.values)
                ChoiceChip(
                  label: Text(category.label),
                  selected: _details.licenceCategory == category,
                  onSelected: (_) => _c.setDetails(
                    _details.copyWith(licenceCategory: category),
                  ),
                  selectedColor: AppColors.cyan.withValues(alpha: 0.18),
                  side: BorderSide(
                    color: _details.licenceCategory == category
                        ? AppColors.cyan
                        : AppColors.line,
                  ),
                ),
            ],
          ),
          if (error('licence_category') case final message?) ...[
            const SizedBox(height: 6),
            _fieldMessage(message, warning: isWarning('licence_category')),
          ],
          const SizedBox(height: 16),
          _DateTile(
            label: 'Permis valable jusqu’au',
            value: _details.licenceExpiry,
            error: error('licence_expiry'),
            warning: isWarning('licence_expiry'),
            onPicked: (date) =>
                _c.setDetails(_details.copyWith(licenceExpiry: date)),
          ),
          const SizedBox(height: 10),
          _DateTile(
            label: 'Assurance valable jusqu’au',
            value: _details.insuranceExpiry,
            error: error('insurance_expiry'),
            warning: isWarning('insurance_expiry'),
            onPicked: (date) =>
                _c.setDetails(_details.copyWith(insuranceExpiry: date)),
          ),
          if (VehicleCompliance.needsInspection(vehicle)) ...[
            const SizedBox(height: 10),
            _DateTile(
              label: 'Visite technique valable jusqu’au',
              value: _details.inspectionExpiry,
              error: error('inspection_expiry'),
              warning: isWarning('inspection_expiry'),
              onPicked: (date) =>
                  _c.setDetails(_details.copyWith(inspectionExpiry: date)),
            ),
          ],
          if (VehicleCompliance.needsWeights(vehicle)) ...[
            const SizedBox(height: 16),
            _textField(
              controller: _ptac,
              label: 'PTAC (poids total autorisé en charge)',
              hint: 'En kg, sur la carte grise',
              icon: Icons.scale_outlined,
              suffix: 'kg',
              number: true,
              error: error('ptac'),
              onChanged: (value) =>
                  _c.setDetails(_details.copyWith(ptacKg: int.tryParse(value))),
            ),
            const SizedBox(height: 12),
            _textField(
              controller: _empty,
              label: 'Poids à vide',
              hint: 'En kg, sur la carte grise',
              icon: Icons.local_shipping_outlined,
              suffix: 'kg',
              number: true,
              error: error('empty_weight'),
              onChanged: (value) => _c.setDetails(
                _details.copyWith(emptyWeightKg: int.tryParse(value)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required ValueChanged<String> onChanged,
    String? error,
    bool warning = false,
    String? suffix,
    bool number = false,
  }) {
    final color = warning ? _warning : _danger;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      keyboardType: number ? TextInputType.number : TextInputType.text,
      textCapitalization: TextCapitalization.characters,
      inputFormatters: number
          ? [FilteringTextInputFormatter.digitsOnly]
          : const [],
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon),
        suffixText: suffix,
        errorText: error,
        errorMaxLines: 3,
        errorStyle: TextStyle(color: color),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: 2),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

// ------------------------------------------------------------ building blocks

BoxDecoration _cardDecoration({Color? border}) => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(18),
  border: Border.all(color: border ?? AppColors.line),
);

Widget _sectionTitle(String text) => Text(
  text,
  style: const TextStyle(
    color: AppColors.navy,
    fontSize: 17,
    fontWeight: FontWeight.w800,
  ),
);

Widget _fieldMessage(String text, {bool warning = false}) => Text(
  text,
  style: TextStyle(color: warning ? _warning : _danger, fontSize: 12),
);

String _formatDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

class _InlineMessage extends StatelessWidget {
  const _InlineMessage({required this.text, required this.color, this.icon});

  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon ?? Icons.error_outline_rounded, color: color, size: 20),
          const SizedBox(width: 10),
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

class _RejectionBanner extends StatelessWidget {
  const _RejectionBanner({required this.note, required this.count});

  final String? note;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(border: _danger.withValues(alpha: 0.5))
          .copyWith(color: _danger.withValues(alpha: 0.06)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.report_gmailerrorred_rounded, color: _danger),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Dossier à corriger',
                  style: TextStyle(
                    color: _danger,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '$count élément(s) refusé(s) par notre équipe. Reprenez les photos '
            'ou informations signalées en rouge, puis renvoyez votre dossier.',
            style: const TextStyle(color: AppColors.navy, height: 1.35),
          ),
          if (note != null && note!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '« ${note!.trim()} »',
              style: const TextStyle(
                color: AppColors.muted,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GuidelinesCard extends StatelessWidget {
  const _GuidelinesCard({
    required this.ready,
    required this.total,
    required this.onShowExamples,
  });

  final int ready;
  final int total;
  final VoidCallback onShowExamples;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Photos des documents',
                  style: TextStyle(
                    color: AppColors.navy,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '$ready / $total',
                style: const TextStyle(
                  color: AppColors.cyan,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : ready / total,
              minHeight: 6,
              backgroundColor: AppColors.line,
              color: AppColors.cyan,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Photographiez le document original, en entier, net et sans '
            'reflet. Les captures d’écran et photocopies sont refusées.',
            style: TextStyle(color: AppColors.muted, height: 1.35),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onShowExamples,
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: const Text('Voir les exemples'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                foregroundColor: AppColors.navy,
                textStyle: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 14,
                color: AppColors.muted,
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Vos documents ne servent qu’à vérifier votre identité et '
                  'votre véhicule. Seule l’équipe ResiDry y a accès.',
                  style: TextStyle(color: AppColors.muted, fontSize: 11),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DocumentCard extends StatelessWidget {
  const _DocumentCard({
    required this.kind,
    required this.controller,
    required this.rejections,
    required this.onPick,
  });

  final DocumentKind kind;
  final DriverOnboardingController controller;
  final Map<String, String> rejections;
  final void Function(DocumentKind kind, DocumentSide side) onPick;

  @override
  Widget build(BuildContext context) {
    final reasons = [
      for (final side in kind.sides)
        if (rejections[documentKey(kind, side)] case final reason?)
          kind.sides.length > 1 ? '${side.label} : $reason' : reason,
    ];
    final ready = kind.sides.every(
      (side) => controller.isPhotoReady(kind, side),
    );
    final missing = reasons.isNotEmpty && !ready;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(
        border: missing
            ? _danger.withValues(alpha: 0.6)
            : ready
            ? _success.withValues(alpha: 0.5)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.cyan.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(kind.icon, color: AppColors.navy, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  kind.label,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (ready)
                const Icon(Icons.check_circle_rounded, color: _success),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            kind.hint,
            style: const TextStyle(color: AppColors.muted, fontSize: 13),
          ),
          for (final reason in reasons) ...[
            const SizedBox(height: 8),
            _InlineMessage(text: 'Refusé — $reason', color: _danger),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < kind.sides.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  child: _PhotoSlot(
                    kind: kind,
                    side: kind.sides[i],
                    controller: controller,
                    onTap: () => onPick(kind, kind.sides[i]),
                  ),
                ),
              ],
              // Keep single photos the same size as a recto/verso slot.
              if (kind.sides.length == 1) ...[
                const SizedBox(width: 12),
                const Expanded(child: SizedBox()),
              ],
            ],
          ),
          // Why an upload failed (the slot only says « Échec »).
          for (final side in kind.sides)
            if (controller.uploadError(kind, side) case final error?) ...[
              const SizedBox(height: 8),
              _InlineMessage(
                text: kind.sides.length > 1 ? '${side.label} : $error' : error,
                color: _danger,
              ),
            ],
        ],
      ),
    );
  }
}

class _PhotoSlot extends StatelessWidget {
  const _PhotoSlot({
    required this.kind,
    required this.side,
    required this.controller,
    required this.onTap,
  });

  final DocumentKind kind;
  final DocumentSide side;
  final DriverOnboardingController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final photo = controller.draft.photo(kind, side);
    final uploading = controller.isUploading(kind, side);
    final error = controller.uploadError(kind, side);
    final ready = controller.isPhotoReady(kind, side);
    final file = photo?.localPath == null ? null : File(photo!.localPath!);
    final hasPreview = file != null && file.existsSync();
    final label = kind == DocumentKind.selfie ? 'Selfie' : side.label;

    return Semantics(
      button: true,
      label: '$label ${kind.label}',
      child: InkWell(
        onTap: uploading ? null : onTap,
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio: 1.55,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: error != null
                    ? _danger
                    : ready
                    ? _success
                    : AppColors.muted.withValues(alpha: 0.45),
                width: ready || error != null ? 1.6 : 1,
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hasPreview)
                  Image.file(file, fit: BoxFit.cover, cacheWidth: 400)
                else if (photo?.uploaded ?? false)
                  const Center(
                    child: Icon(
                      Icons.cloud_done_outlined,
                      color: _success,
                      size: 30,
                    ),
                  )
                else
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        kind.cameraOnly
                            ? Icons.photo_camera_front_outlined
                            : Icons.add_a_photo_outlined,
                        color: AppColors.muted,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                if (uploading)
                  const ColoredBox(
                    color: Color(0x88FFFFFF),
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                    ),
                  ),
                if (hasPreview || (photo?.uploaded ?? false))
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: _SlotBadge(
                      text: uploading
                          ? 'Envoi…'
                          : error != null
                          ? 'Échec'
                          : label,
                      color: error != null
                          ? _danger
                          : ready
                          ? _success
                          : AppColors.navy,
                    ),
                  ),
                if (error != null)
                  Positioned(
                    right: 2,
                    top: 2,
                    child: IconButton.filledTonal(
                      tooltip: 'Renvoyer',
                      iconSize: 18,
                      onPressed: () => controller.retryUpload(kind, side),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SlotBadge extends StatelessWidget {
  const _SlotBadge({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({
    required this.label,
    required this.value,
    required this.onPicked,
    this.error,
    this.warning = false,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onPicked;
  final String? error;
  final bool warning;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: value ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 20),
      helpText: label,
    );
    if (picked != null) onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    final color = error == null
        ? AppColors.line
        : warning
        ? _warning
        : _danger;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => _pick(context),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color),
            ),
            child: Row(
              children: [
                const Icon(Icons.event_outlined, color: AppColors.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value == null
                            ? 'Choisir une date'
                            : _formatDate(value!),
                        style: TextStyle(
                          color: value == null
                              ? AppColors.muted
                              : AppColors.navy,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
              ],
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: _fieldMessage(error!, warning: warning),
          ),
        ],
      ],
    );
  }
}

/// Shows how the declared load compares with the carte grise.
class _LoadCheckCard extends StatelessWidget {
  const _LoadCheckCard({
    required this.vehicle,
    required this.capacityKg,
    required this.details,
    required this.report,
    required this.onAdjust,
  });

  final VehicleType vehicle;
  final double capacityKg;
  final VehicleDetails details;
  final ComplianceReport report;
  final VoidCallback onAdjust;

  @override
  Widget build(BuildContext context) {
    final declared = capacityKg.toStringAsFixed(0);
    if (!VehicleCompliance.needsWeights(vehicle)) {
      return _InlineMessage(
        icon: Icons.info_outline_rounded,
        color: AppColors.navy,
        text:
            '${vehicle.label} : $declared kg déclarés, dans la limite de '
            '${vehicle.maxCapacityKg.toStringAsFixed(0)} kg prévue pour ce '
            'type de véhicule.',
      );
    }

    final payload = report.payloadKg;
    if (payload == null) {
      return const _InlineMessage(
        icon: Icons.scale_outlined,
        color: AppColors.muted,
        text:
            'Renseignez le PTAC et le poids à vide pour vérifier que votre '
            'véhicule peut transporter la charge déclarée.',
      );
    }

    final overloaded = report.forField('capacity').any((i) => i.blocking);
    final color = overloaded ? _danger : _success;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(border: color.withValues(alpha: 0.5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _calcRow('PTAC', '${details.ptacKg} kg'),
          _calcRow('− Poids à vide', '${details.emptyWeightKg} kg'),
          _calcRow('− Conducteur', '${VehicleCompliance.driverAllowanceKg} kg'),
          const Divider(height: 18),
          _calcRow('Charge autorisée', '$payload kg', bold: true),
          _calcRow('Charge déclarée', '$declared kg', bold: true, color: color),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                overloaded ? Icons.cancel_rounded : Icons.check_circle_rounded,
                color: color,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  overloaded
                      ? 'Votre carte grise ne permet pas de transporter '
                            '$declared kg.'
                      : 'Conforme à votre carte grise.',
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (overloaded) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onAdjust,
              icon: const Icon(Icons.tune_rounded),
              label: Text(
                'Ajuster à ${report.maxCapacityKg.toStringAsFixed(0)} kg',
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.navy,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _calcRow(
    String label,
    String value, {
    bool bold = false,
    Color? color,
  }) {
    final style = TextStyle(
      color: color ?? (bold ? AppColors.navy : AppColors.muted),
      fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}

/// AI reading of the carte grise (n8n + Gemini): it compares the PTAC,
/// the empty weight, the plate and the vehicle type with what the driver
/// typed. Advice only: it never blocks, and an administrator decides.
class _PrecheckCard extends StatelessWidget {
  const _PrecheckCard({
    required this.controller,
    required this.onRun,
    required this.onApplyWeights,
  });

  final DriverOnboardingController controller;
  final VoidCallback onRun;
  final VoidCallback onApplyWeights;

  static Color colorOf(PrecheckVerdict verdict) => switch (verdict) {
    PrecheckVerdict.conforme => _success,
    PrecheckVerdict.toVerify => _warning,
    PrecheckVerdict.inconsistent || PrecheckVerdict.retakePhoto => _danger,
  };

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.precheck;
    final stale = p != null && !c.precheckCurrent;
    final color = p == null || stale ? AppColors.navy : colorOf(p.verdict);

    return Container(
      key: const ValueKey('precheck-card'),
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(border: color.withValues(alpha: 0.45)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: AppColors.purple),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  p == null
                      ? 'L’IA lit votre carte grise et la compare à vos saisies.'
                      : stale
                      ? 'Vous avez modifié des valeurs : relancez la vérification.'
                      : p.verdict.label,
                  style: TextStyle(
                    color: p == null || stale ? AppColors.navy : color,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (p != null && !stale) ...[
            const SizedBox(height: 6),
            Text(p.summary, style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 10),
            for (final check in p.checks) _PrecheckRow(check: check),
            if (p.qualityIssues.isNotEmpty) ...[
              const SizedBox(height: 6),
              _InlineMessage(
                icon: Icons.photo_camera_outlined,
                color: _warning,
                text:
                    'Qualité de la photo : ${p.qualityIssues.map((q) => RegistrationPrecheck.qualityLabels[q] ?? q).join(', ')}.',
              ),
            ],
            if (p.notes.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                p.notes,
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
            if (p.weightsDiffer) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const ValueKey('precheck-apply'),
                onPressed: onApplyWeights,
                icon: const Icon(Icons.edit_note_rounded),
                label: const Text('Corriger avec les valeurs lues'),
              ),
            ],
          ],
          if (c.precheckError case final error?) ...[
            const SizedBox(height: 10),
            _InlineMessage(
              color: _danger,
              text: '$error Vous pouvez continuer sans l’IA.',
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('precheck-run'),
            onPressed: c.prechecking || !c.canPrecheck ? null : onRun,
            icon: c.prechecking
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.document_scanner_outlined),
            label: Text(
              c.prechecking
                  ? 'Lecture de la carte grise…'
                  : p == null
                  ? 'Pré-vérifier ma carte grise'
                  : 'Relancer la pré-vérification',
            ),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.purple,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            c.canPrecheck
                ? 'Facultatif. Seule la carte grise est envoyée '
                      'à l’IA (Google Gemini). C’est un avis : un administrateur '
                      'valide votre dossier.'
                : 'Ajoutez la photo de la carte grise pour lancer la vérification.',
            style: const TextStyle(color: AppColors.muted, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}

class _PrecheckRow extends StatelessWidget {
  const _PrecheckRow({required this.check});

  final PrecheckCheck check;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (check.status) {
      PrecheckStatus.ok => (Icons.check_circle_rounded, _success),
      PrecheckStatus.different => (Icons.cancel_rounded, _danger),
      PrecheckStatus.unreadable => (Icons.help_rounded, _warning),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              check.message,
              style: const TextStyle(color: AppColors.ink, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
