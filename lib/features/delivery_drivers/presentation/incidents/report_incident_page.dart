import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/ai_assistant_service.dart';
import '../../data/incident_repository.dart';
import '../../models/incident.dart';
import '../../models/mission.dart';

/// Picks a photo; replaced in tests.
typedef IncidentPhotoPicker = Future<XFile?> Function(ImageSource source);

/// Form to report a problem on a mission: type, description, photo.
class ReportIncidentPage extends StatefulWidget {
  const ReportIncidentPage({
    super.key,
    required this.mission,
    required this.repository,
    this.pickPhoto,
    this.ai,
  });

  final Mission mission;
  final IncidentRepository repository;
  final IncidentPhotoPicker? pickPhoto;

  /// Null: the ResiDry AI through n8n.
  final AiAssistantService? ai;

  /// Opens the form; returns the incident once saved.
  static Future<Incident?> open(
    BuildContext context, {
    required Mission mission,
    required IncidentRepository repository,
  }) => Navigator.of(context).push<Incident>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          ReportIncidentPage(mission: mission, repository: repository),
    ),
  );

  @override
  State<ReportIncidentPage> createState() => _ReportIncidentPageState();
}

class _ReportIncidentPageState extends State<ReportIncidentPage> {
  final _description = TextEditingController();
  IncidentType? _type;
  XFile? _photo;
  bool _sending = false;

  late final AiAssistantService _ai = widget.ai ?? AiAssistantService();
  bool _analyzing = false;
  IncidentAiAdvice? _advice;
  String? _aiError;

  /// True once the driver took the AI's type and text.
  bool _applied = false;

  bool get _canAnalyze =>
      !_sending && !_analyzing && _description.text.trim().isNotEmpty;

  Future<void> _analyze() async {
    if (!_canAnalyze) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _analyzing = true;
      _aiError = null;
    });
    try {
      final advice = await _ai.analyzeIncident(
        description: _description.text,
        missionType: widget.mission.type,
        hint: _type,
        photo: _photo == null ? null : File(_photo!.path),
      );
      if (!mounted) return;
      setState(() {
        _advice = advice;
        _applied = false;
      });
    } on AiUnavailableException catch (error) {
      if (mounted) setState(() => _aiError = error.message);
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  void _applyAdvice() {
    final advice = _advice;
    if (advice == null) return;
    setState(() {
      _type = advice.type;
      if (advice.description.isNotEmpty) {
        _description.text = advice.description.length > 500
            ? advice.description.substring(0, 500)
            : advice.description;
      }
      _applied = true;
    });
    _snack('Suggestions de l’IA appliquées. Vérifiez avant d’envoyer.');
  }

  bool get _canSend =>
      !_sending && _type != null && _description.text.trim().isNotEmpty;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<XFile?> _pick(ImageSource source) {
    final pick = widget.pickPhoto;
    if (pick != null) return pick(source);
    return ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 80, // Re-encoded as JPEG, ~200–500 KB.
    );
  }

  Future<void> _takePhoto(ImageSource source) async {
    try {
      final photo = await _pick(source);
      if (photo != null && mounted) setState(() => _photo = photo);
    } catch (_) {
      _snack('Impossible d’ouvrir l’appareil photo.');
    }
  }

  Future<void> _send() async {
    if (!_canSend) return;
    setState(() => _sending = true);
    try {
      final incident = await widget.repository.report(
        mission: widget.mission,
        type: _type!,
        description: _description.text,
        photo: _photo == null ? null : File(_photo!.path),
        ai: _advice?.toMap(applied: _applied),
      );
      if (!mounted) return;
      Navigator.of(context).pop(incident);
    } on IncidentPhotoUploadException catch (error) {
      _snack('${error.message} Rien n’a été envoyé.');
    } on FirebaseException catch (error) {
      _snack(
        error.code == 'permission-denied'
            ? 'Signalement refusé par Firebase (règles Firestore).'
            : 'Envoi impossible. Vérifiez votre connexion.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.mission;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Signaler un incident',
          style: TextStyle(color: AppColors.navy, fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text(
            '${m.type.label} · ${m.residentName} · Appt ${m.apartment} · '
            'Casier ${m.lockerId}',
            style: const TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          const _Label('Type de problème'),
          for (final type in IncidentType.values)
            _TypeOption(
              type: type,
              selected: _type == type,
              onTap: _sending ? null : () => setState(() => _type = type),
            ),
          const SizedBox(height: 12),
          const _Label('Description'),
          TextField(
            key: const ValueKey('incident-description'),
            controller: _description,
            enabled: !_sending,
            minLines: 3,
            maxLines: 6,
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: _type?.hint ?? 'Décrivez ce qui s’est passé…',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.line),
              ),
            ),
          ),
          const SizedBox(height: 4),
          const _Label('Photo (recommandée)'),
          if (_photo == null)
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.navy,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _sending
                        ? null
                        : () => _takePhoto(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_rounded),
                    label: const Text('Prendre une photo'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: 'Choisir dans la galerie',
                  onPressed: _sending
                      ? null
                      : () => _takePhoto(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                ),
              ],
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                children: [
                  Image.file(
                    File(_photo!.path),
                    height: 220,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      height: 220,
                      color: AppColors.line,
                      alignment: Alignment.center,
                      child: const Icon(Icons.image_outlined, size: 40),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: IconButton.filled(
                      tooltip: 'Retirer la photo',
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                      ),
                      onPressed: _sending
                          ? null
                          : () => setState(() => _photo = null),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            key: const ValueKey('incident-ai'),
            style: OutlinedButton.styleFrom(
              foregroundColor: _aiPurple,
              side: const BorderSide(color: _aiPurple),
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _canAnalyze ? _analyze : null,
            icon: _analyzing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome_rounded),
            label: Text(
              _analyzing
                  ? 'Analyse en cours…'
                  : _advice == null
                  ? 'Analyser avec l’IA'
                  : 'Relancer l’analyse IA',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          if (_description.text.trim().isEmpty && _advice == null)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Écrivez quelques mots : l’IA propose le bon type, une '
                'description claire, la gravité et quoi faire.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ),
          if (_aiError != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _AiErrorCard(message: _aiError!),
            ),
          if (_advice != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: AiAdviceCard(
                advice: _advice!,
                hasPhoto: _photo != null,
                applied: _applied,
                onApply: _sending ? null : _applyAdvice,
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE77B32),
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _canSend ? _send : null,
            icon: _sending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.report_problem_outlined),
            label: Text(
              _sending
                  ? (_photo != null ? 'Envoi de la photo…' : 'Envoi…')
                  : 'Envoyer le signalement',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ),
    );
  }
}

const _aiPurple = Color(0xFF7457E8);

Color severityColor(String severity) => switch (severity) {
  'faible' => const Color(0xFF2E9E6B),
  'moyenne' => const Color(0xFFD4A017),
  'haute' => const Color(0xFFE77B32),
  _ => const Color(0xFFE45858),
};

/// What the AI proposes for the incident; the driver decides.
class AiAdviceCard extends StatelessWidget {
  const AiAdviceCard({
    super.key,
    required this.advice,
    required this.hasPhoto,
    required this.applied,
    required this.onApply,
  });

  final IncidentAiAdvice advice;
  final bool hasPhoto;
  final bool applied;
  final VoidCallback? onApply;

  @override
  Widget build(BuildContext context) {
    final severity = severityColor(advice.severity);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _aiPurple.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _aiPurple.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                color: _aiPurple,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Analyse IA',
                  style: TextStyle(
                    color: AppColors.navy,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                'Confiance ${(advice.confidence * 100).round()} %',
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _Chip(
                icon: advice.type.icon,
                text: advice.type.label,
                color: AppColors.navy,
              ),
              _Chip(
                icon: Icons.priority_high_rounded,
                text: 'Gravité : ${advice.severity}',
                color: severity,
              ),
            ],
          ),
          if (advice.description.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '« ${advice.description} »',
              style: const TextStyle(
                color: AppColors.navy,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          if (advice.actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'À faire maintenant',
              style: TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w700,
              ),
            ),
            for (final action in advice.actions)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  ', style: TextStyle(color: _aiPurple)),
                    Expanded(
                      child: Text(
                        action,
                        style: const TextStyle(color: AppColors.navy),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (hasPhoto) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  advice.photoMatches
                      ? Icons.check_circle_outline_rounded
                      : Icons.warning_amber_rounded,
                  size: 18,
                  color: advice.photoMatches
                      ? const Color(0xFF2E9E6B)
                      : const Color(0xFFE77B32),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    advice.photoMatches
                        ? 'Photo cohérente${advice.photoSummary.isEmpty ? '' : ' : ${advice.photoSummary}'}'
                        : 'La photo ne semble pas montrer le problème'
                              '${advice.photoSummary.isEmpty ? '' : ' : ${advice.photoSummary}'}',
                    style: TextStyle(
                      color: advice.photoMatches
                          ? AppColors.navy
                          : const Color(0xFFB4561C),
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: _aiPurple,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: applied ? null : onApply,
              icon: Icon(
                applied ? Icons.check_rounded : Icons.done_all_rounded,
              ),
              label: Text(
                applied
                    ? 'Suggestions appliquées'
                    : 'Appliquer le type et la description',
              ),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'L’IA peut se tromper : vous restez responsable du signalement.',
            style: TextStyle(color: AppColors.muted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _AiErrorCard extends StatelessWidget {
  const _AiErrorCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.cloud_off_rounded, color: Color(0xFFB4561C)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$message\nVous pouvez envoyer le signalement sans l’IA.',
              style: const TextStyle(color: Color(0xFF7A3B10), fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.navy,
        fontWeight: FontWeight.w800,
        fontSize: 15,
      ),
    ),
  );
}

class _TypeOption extends StatelessWidget {
  const _TypeOption({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final IncidentType type;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const orange = Color(0xFFE77B32);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? orange.withValues(alpha: 0.08) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? orange : AppColors.line,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(type.icon, color: selected ? orange : AppColors.navy),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        type.label,
                        style: const TextStyle(
                          color: AppColors.navy,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        type.hint,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? orange : AppColors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
