import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../casiers/presentation/widgets/casier_components.dart';
import '../data/driver_document_storage.dart';
import '../data/driver_onboarding_repository.dart';
import '../domain/driver_documents.dart';
import '../domain/driver_onboarding_draft.dart';
import '../domain/driver_verification.dart';
import '../domain/registration_precheck.dart';
import 'driver_zone_widgets.dart';

const _danger = Color(0xFFE45858);
const _warning = Color(0xFFE77B32);
const _success = Color(0xFF16A34A);

String _formatDate(DateTime? date) => date == null
    ? '—'
    : '${date.day.toString().padLeft(2, '0')}/'
          '${date.month.toString().padLeft(2, '0')}/${date.year}';

/// Administrator list of driver applications waiting for review.
class AdminDriverVerificationView extends StatelessWidget {
  const AdminDriverVerificationView({
    super.key,
    this.repository = const DriverVerificationReviewRepository(),
  });

  final DriverVerificationReviewRepository repository;

  @override
  Widget build(BuildContext context) {
    if (Firebase.apps.isEmpty) {
      return const Center(child: Text('Firebase n’est pas configuré.'));
    }
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: repository.pending(),
      builder: (context, snapshot) {
        final docs = snapshot.data ?? const [];
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            const PageHeading(
              title: 'Validation des livreurs',
              subtitle:
                  'Contrôlez les documents avant d’activer un compte livreur.',
            ),
            const SizedBox(height: 18),
            const AdminZoneChangesSection(),
            if (snapshot.hasError)
              _Notice(
                icon: Icons.lock_outline_rounded,
                text: switch (snapshot.error) {
                  FirebaseException(code: 'permission-denied') =>
                    'Lecture refusée par Firebase. Publiez les règles '
                        'Firestore (fichier firestore.rules) et vérifiez que '
                        'votre compte a le rôle « Administrateur » dans users.',
                  final error => 'Lecture impossible : $error',
                },
                color: _danger,
              )
            else if (!snapshot.hasData)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (docs.isEmpty)
              const _Notice(
                icon: Icons.verified_rounded,
                text: 'Aucun dossier en attente.',
                color: _success,
              )
            else
              for (final doc in docs)
                _ApplicationCard(
                  uid: doc.id,
                  data: doc.data(),
                  repository: repository,
                ),
          ],
        );
      },
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Everything the review needs, read from `drivers/{uid}`.
class _Application {
  _Application(this.uid, Map<String, dynamic> data)
    : name = (data['full_name'] as String?) ?? 'Livreur',
      email = data['email'] as String?,
      vehicle = VehicleType.fromId(data['vehicle_type'] as String?),
      capacityKg = (data['capacity_kg'] as num?)?.toDouble(),
      details = VehicleDetails.fromJson(data['vehicle_details']),
      submittedAt =
          ((data['verification'] as Map?)?['submitted_at'] as Timestamp?)
              ?.toDate(),
      photos = _photos(data['documents']),
      precheck = data['ai_precheck'] is Map
          ? RegistrationPrecheck.fromJson(
              Map<String, dynamic>.from(data['ai_precheck'] as Map),
              declared: const {},
            )
          : null;

  final String uid;

  /// AI reading of the carte grise, sent with the application.
  final RegistrationPrecheck? precheck;
  final String name;
  final String? email;
  final VehicleType? vehicle;
  final double? capacityKg;
  final VehicleDetails details;
  final DateTime? submittedAt;

  /// Uploaded photos in display order.
  final List<DocumentPhoto> photos;

  ComplianceReport? get compliance => vehicle == null
      ? null
      : VehicleCompliance.evaluate(
          vehicle: vehicle!,
          capacityKg: capacityKg ?? vehicle!.defaultCapacityKg,
          details: details,
          today: DateTime.now(),
        );

  static List<DocumentPhoto> _photos(Object? raw) {
    if (raw is! Map) return const [];
    final photos = <DocumentPhoto>[];
    for (final kind in DocumentKind.values) {
      for (final side in kind.sides) {
        final photo = DocumentPhoto.fromJson(raw[documentKey(kind, side)]);
        if (photo != null && photo.uploaded) photos.add(photo);
      }
    }
    return photos;
  }
}

class _ApplicationCard extends StatelessWidget {
  const _ApplicationCard({
    required this.uid,
    required this.data,
    required this.repository,
  });

  final String uid;
  final Map<String, dynamic> data;
  final DriverVerificationReviewRepository repository;

  @override
  Widget build(BuildContext context) {
    final app = _Application(uid, data);
    final report = app.compliance;
    final blocking = report?.issues.where((i) => i.blocking).length ?? 0;
    final warnings = report?.issues.where((i) => !i.blocking).length ?? 0;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DriverApplicationReviewPage(
              uid: uid,
              data: data,
              repository: repository,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: AppColors.navy,
                child: Icon(
                  app.vehicle?.icon ?? Icons.person_rounded,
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
                      app.name,
                      style: const TextStyle(
                        color: AppColors.navy,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${app.vehicle?.label ?? '—'} · '
                      '${app.capacityKg?.toStringAsFixed(0) ?? '—'} kg · '
                      'envoyé le ${_formatDate(app.submittedAt)}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (blocking > 0)
                const StatusPill('À risque', color: _danger)
              else if (app.precheck?.verdict
                  case PrecheckVerdict.inconsistent ||
                      PrecheckVerdict.retakePhoto)
                const StatusPill('IA : incohérent', color: _danger)
              else if (warnings > 0)
                const StatusPill('Alertes', color: _warning)
              else
                const StatusPill('À vérifier'),
            ],
          ),
        ),
      ),
    );
  }
}

/// Detailed review of one application: photos, entered values, automatic
/// checks, a checklist and the decision.
class DriverApplicationReviewPage extends StatefulWidget {
  const DriverApplicationReviewPage({
    super.key,
    required this.uid,
    required this.data,
    this.repository = const DriverVerificationReviewRepository(),
    this.storage = const DriverDocumentStorage(),
  });

  final String uid;
  final Map<String, dynamic> data;
  final DriverVerificationReviewRepository repository;
  final DriverDocumentStorage storage;

  @override
  State<DriverApplicationReviewPage> createState() =>
      _DriverApplicationReviewPageState();
}

class _DriverApplicationReviewPageState
    extends State<DriverApplicationReviewPage> {
  static const _reasons = [
    'Photo floue ou illisible',
    'Reflet sur le document',
    'Document incomplet ou coupé',
    'Photocopie ou capture d’écran',
    'Document expiré',
    'Ne correspond pas aux informations déclarées',
    'Le visage ne correspond pas à la pièce d’identité',
  ];

  late final _Application _app = _Application(widget.uid, widget.data);

  /// Refused items: document key (or details key) → reason.
  final Map<String, String> _rejections = {};
  final Set<int> _checked = {};
  bool _busy = false;

  List<String> get _checklist => [
    'Le visage du selfie correspond à la photo de la CIN.',
    if (_app.vehicle != VehicleType.bike) ...[
      'Le nom est le même sur la CIN et le permis.',
      'La catégorie et la validité du permis correspondent.',
      'L’immatriculation est la même sur la carte grise et l’assurance.',
    ],
    if (VehicleCompliance.needsWeights(_app.vehicle))
      'Le PTAC et le poids à vide correspondent à la carte grise.',
    'Les documents sont des originaux, lisibles et non modifiés.',
  ];

  bool get _canApprove =>
      !_busy &&
      _rejections.isEmpty &&
      _checked.length == _checklist.length &&
      (_app.compliance?.ok ?? false);

  Future<void> _approve() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Approuver ce livreur ?'),
        content: Text(
          '${_app.name} pourra recevoir des missions avec une capacité de '
          '${_app.capacityKg?.toStringAsFixed(0)} kg.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: _success),
            child: const Text('Approuver'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(
      () => widget.repository.approve(widget.uid),
      'Livreur approuvé.',
    );
  }

  Future<void> _reject() async {
    final noteController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Renvoyer le dossier ?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_rejections.length} élément(s) refusé(s). Le livreur devra '
              'les corriger puis renvoyer son dossier.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Message au livreur (facultatif)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: _danger),
            child: const Text('Refuser'),
          ),
        ],
      ),
    );
    final note = noteController.text.trim();
    noteController.dispose();
    if (confirmed != true) return;
    await _run(
      () => widget.repository.reject(
        widget.uid,
        rejections: Map.of(_rejections),
        note: note.isEmpty ? null : note,
      ),
      'Dossier renvoyé au livreur.',
    );
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Action impossible. Réessayez.')),
      );
    }
  }

  Future<void> _toggleRejection(String key, String title) async {
    if (_rejections.containsKey(key)) {
      setState(() => _rejections.remove(key));
      return;
    }
    final reason = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                'Refuser : $title',
                style: const TextStyle(
                  color: AppColors.navy,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            for (final reason in _reasons)
              ListTile(
                title: Text(reason),
                onTap: () => Navigator.pop(sheetContext, reason),
              ),
          ],
        ),
      ),
    );
    if (reason != null) setState(() => _rejections[key] = reason);
  }

  @override
  Widget build(BuildContext context) {
    final app = _app;
    final report = app.compliance;
    final details = app.details;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.cream,
        surfaceTintColor: Colors.transparent,
        title: Text(
          app.name,
          style: const TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          _section(
            'Contrôles automatiques',
            child: _ChecksCard(app: app, report: report),
          ),
          if (VehicleCompliance.needsWeights(app.vehicle))
            _section(
              'Pré-vérification IA de la carte grise',
              child: _AdminPrecheckCard(precheck: app.precheck),
            ),
          if (app.vehicle != VehicleType.bike)
            _section(
              'Informations déclarées',
              trailing: _RejectToggle(
                rejected: _rejections.containsKey(
                  DriverVerification.detailsKey,
                ),
                onTap: () => _toggleRejection(
                  DriverVerification.detailsKey,
                  'informations déclarées',
                ),
              ),
              child: Column(
                children: [
                  DetailTile(
                    label: 'Immatriculation',
                    value: details.plate ?? '—',
                    icon: Icons.pin_outlined,
                  ),
                  const SizedBox(height: 8),
                  DetailTile(
                    label: 'Permis',
                    value:
                        '${details.licenceCategory?.label ?? '—'} · valable '
                        'jusqu’au ${_formatDate(details.licenceExpiry)}',
                    icon: Icons.credit_card_rounded,
                  ),
                  const SizedBox(height: 8),
                  DetailTile(
                    label: 'Assurance',
                    value: 'jusqu’au ${_formatDate(details.insuranceExpiry)}',
                    icon: Icons.verified_user_outlined,
                  ),
                  if (VehicleCompliance.needsInspection(app.vehicle)) ...[
                    const SizedBox(height: 8),
                    DetailTile(
                      label: 'Visite technique',
                      value:
                          'jusqu’au ${_formatDate(details.inspectionExpiry)}',
                      icon: Icons.fact_check_outlined,
                    ),
                  ],
                  if (VehicleCompliance.needsWeights(app.vehicle)) ...[
                    const SizedBox(height: 8),
                    DetailTile(
                      label: 'Carte grise',
                      value:
                          'PTAC ${details.ptacKg ?? '—'} kg · à vide '
                          '${details.emptyWeightKg ?? '—'} kg',
                      icon: Icons.scale_outlined,
                    ),
                  ],
                ],
              ),
            ),
          _section(
            'Documents',
            child: Column(
              children: [
                if (app.photos.isEmpty)
                  const _Notice(
                    icon: Icons.image_not_supported_outlined,
                    text: 'Aucune photo envoyée.',
                    color: _danger,
                  ),
                for (final photo in app.photos)
                  _PhotoReviewCard(
                    photo: photo,
                    storage: widget.storage,
                    rejection: _rejections[photo.key],
                    onToggleReject: () => _toggleRejection(
                      photo.key,
                      '${photo.kind.label} (${photo.side.label})',
                    ),
                  ),
              ],
            ),
          ),
          _section(
            'À vérifier sur les photos',
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                children: [
                  CheckboxListTile(
                    key: const ValueKey('check-all'),
                    value: _checked.length == _checklist.length
                        ? true
                        : _checked.isEmpty
                        ? false
                        : null,
                    tristate: true,
                    onChanged: (_) => setState(() {
                      if (_checked.length == _checklist.length) {
                        _checked.clear();
                      } else {
                        _checked.addAll(
                          List.generate(_checklist.length, (i) => i),
                        );
                      }
                    }),
                    title: Text(
                      _checked.length == _checklist.length
                          ? 'Tout décocher'
                          : 'Tout cocher (${_checked.length}/${_checklist.length})',
                      style: const TextStyle(
                        color: AppColors.navy,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: AppColors.cyan,
                  ),
                  const Divider(height: 1),
                  for (var i = 0; i < _checklist.length; i++)
                    CheckboxListTile(
                      value: _checked.contains(i),
                      onChanged: (value) => setState(
                        () => value == true
                            ? _checked.add(i)
                            : _checked.remove(i),
                      ),
                      title: Text(
                        _checklist[i],
                        style: const TextStyle(
                          color: AppColors.navy,
                          fontSize: 14,
                        ),
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: AppColors.cyan,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy || _rejections.isEmpty ? null : _reject,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _danger,
                    side: const BorderSide(color: _danger),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    _rejections.isEmpty
                        ? 'Refuser'
                        : 'Refuser (${_rejections.length})',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: _canApprove ? _approve : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: _success,
                    disabledBackgroundColor: AppColors.line,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Approuver'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String title, {required Widget child, Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _ChecksCard extends StatelessWidget {
  const _ChecksCard({required this.app, required this.report});

  final _Application app;
  final ComplianceReport? report;

  @override
  Widget build(BuildContext context) {
    final report = this.report;
    final rows = <Widget>[
      _row(
        Icons.inventory_2_outlined,
        'Capacité déclarée',
        '${app.capacityKg?.toStringAsFixed(0) ?? '—'} kg',
      ),
      if (report?.payloadKg != null)
        _row(
          Icons.scale_outlined,
          'Charge autorisée (PTAC − vide − '
              '${VehicleCompliance.driverAllowanceKg} kg)',
          '${report!.payloadKg} kg',
        ),
    ];
    final issues = report?.issues ?? const <ComplianceIssue>[];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...rows,
          const Divider(height: 20),
          if (issues.isEmpty)
            const Row(
              children: [
                Icon(Icons.check_circle_rounded, color: _success),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Tous les contrôles automatiques sont conformes.',
                    style: TextStyle(
                      color: _success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          for (final issue in issues)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    issue.blocking
                        ? Icons.cancel_rounded
                        : Icons.warning_amber_rounded,
                    color: issue.blocking ? _danger : _warning,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      issue.message,
                      style: TextStyle(
                        color: issue.blocking ? _danger : _warning,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(label, style: const TextStyle(color: AppColors.muted)),
          ),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.navy,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _RejectToggle extends StatelessWidget {
  const _RejectToggle({required this.rejected, required this.onTap});

  final bool rejected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(rejected ? Icons.undo_rounded : Icons.block_rounded, size: 18),
      label: Text(rejected ? 'Annuler le refus' : 'Refuser'),
      style: TextButton.styleFrom(
        foregroundColor: rejected ? AppColors.muted : _danger,
      ),
    );
  }
}

class _PhotoReviewCard extends StatefulWidget {
  const _PhotoReviewCard({
    required this.photo,
    required this.storage,
    required this.rejection,
    required this.onToggleReject,
  });

  final DocumentPhoto photo;
  final DriverDocumentStorage storage;
  final String? rejection;
  final VoidCallback onToggleReject;

  @override
  State<_PhotoReviewCard> createState() => _PhotoReviewCardState();
}

class _PhotoReviewCardState extends State<_PhotoReviewCard> {
  late final Future<ImageProvider> _image = widget.storage.image(
    widget.photo.storagePath!,
  );

  void _openFullScreen(ImageProvider image) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(
              '${widget.photo.kind.label} · ${widget.photo.side.label}',
            ),
          ),
          body: InteractiveViewer(
            maxScale: 6,
            child: Center(child: Image(image: image)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final rejected = widget.rejection != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: rejected ? _danger : AppColors.line,
          width: rejected ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(photo.kind.icon, color: AppColors.navy, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${photo.kind.label} · ${photo.side.label}',
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _RejectToggle(rejected: rejected, onTap: widget.onToggleReject),
            ],
          ),
          const SizedBox(height: 8),
          AspectRatio(
            aspectRatio: 1.55,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ColoredBox(
                color: AppColors.canvas,
                child: FutureBuilder<ImageProvider>(
                  future: _image,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(
                        child: Text(
                          'Photo inaccessible',
                          style: TextStyle(color: AppColors.muted),
                        ),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    return GestureDetector(
                      onTap: () => _openFullScreen(snapshot.data!),
                      child: Image(
                        image: snapshot.data!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          if (rejected) ...[
            const SizedBox(height: 8),
            Text(
              'Refusé : ${widget.rejection}',
              style: const TextStyle(
                color: _danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The AI opinion on the carte grise, for the administrator. The admin
/// still compares the photo with the values: this is only a help.
class _AdminPrecheckCard extends StatelessWidget {
  const _AdminPrecheckCard({required this.precheck});

  final RegistrationPrecheck? precheck;

  @override
  Widget build(BuildContext context) {
    final p = precheck;
    final decoration = BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.line),
    );
    if (p == null) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: decoration,
        child: const Text(
          'Le livreur n’a pas lancé la pré-vérification IA (ou a modifié '
          'ses valeurs après). Vérifiez la carte grise à la main.',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    }
    final color = switch (p.verdict) {
      PrecheckVerdict.conforme => _success,
      PrecheckVerdict.toVerify => _warning,
      _ => _danger,
    };
    String kg(int? v) => v == null ? '—' : '$v kg';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: decoration.copyWith(
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, color: AppColors.purple),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  p.verdict.label,
                  style: TextStyle(color: color, fontWeight: FontWeight.w800),
                ),
              ),
              if (p.confidence != null)
                Text(
                  'confiance ${(p.confidence! * 100).round()} %',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(p.summary, style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 10),
          Text(
            'Lu par l’IA : ${p.readPlate ?? '—'} · PTAC ${kg(p.readPtacKg)} · '
            'à vide ${kg(p.readEmptyWeightKg)} · charge possible '
            '${kg(p.readPayloadKg)}',
            style: const TextStyle(
              color: AppColors.navy,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          for (final check in p.checks)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    switch (check.status) {
                      PrecheckStatus.ok => Icons.check_circle_rounded,
                      PrecheckStatus.different => Icons.cancel_rounded,
                      PrecheckStatus.unreadable => Icons.help_rounded,
                    },
                    size: 17,
                    color: switch (check.status) {
                      PrecheckStatus.ok => _success,
                      PrecheckStatus.different => _danger,
                      PrecheckStatus.unreadable => _warning,
                    },
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      check.message,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          if (p.qualityIssues.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Photo : ${p.qualityIssues.map((q) => RegistrationPrecheck.qualityLabels[q] ?? q).join(', ')}',
                style: const TextStyle(color: _warning, fontSize: 12),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Vérifié le ${_formatDate(p.checkedAt)}. Avis automatique : '
            'c’est vous qui décidez.',
            style: const TextStyle(color: AppColors.muted, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}
