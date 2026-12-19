import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../core/services/ai_maintenance_report_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/models/maintenance_report.dart';

class MaintenanceReportPage extends StatefulWidget {
  const MaintenanceReportPage({
    super.key,
    required this.report,
    this.onApplyRecommendedStatus,
    this.onReportChanged,
  });

  final MaintenanceReport report;
  final ValueChanged<String>? onApplyRecommendedStatus;
  final ValueChanged<MaintenanceReport>? onReportChanged;

  @override
  State<MaintenanceReportPage> createState() => _MaintenanceReportPageState();
}

class _MaintenanceReportPageState extends State<MaintenanceReportPage> {
  static const _aiColor = Color(0xFF7C3AED);
  late MaintenanceReport _report;

  @override
  void initState() {
    super.initState();
    _report = widget.report;
  }

  Color get _severityColor {
    switch (_report.severity) {
      case 'CRITIQUE':
        return Colors.red.shade600;
      case 'URGENT':
        return Colors.deepOrange.shade600;
      case 'SURVEILLANCE':
        return Colors.amber.shade700;
      case 'NOMINAL':
      default:
        return Colors.green.shade600;
    }
  }

  Future<void> _toggleChecklistItem(String itemId, bool done) async {
    final updatedChecklist = _report.checklist
        .map((item) => item.id == itemId ? item.copyWith(done: done) : item)
        .toList();
    final updated = _report.copyWith(checklist: updatedChecklist);
    setState(() => _report = updated);
    widget.onReportChanged?.call(updated);
    await AiMaintenanceReportService.instance.saveReport(updated);
  }

  Future<void> _copyReport() async {
    await Clipboard.setData(
      ClipboardData(text: _report.toFormattedShareText()),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Rapport de maintenance copié dans le presse-papiers !'),
        backgroundColor: AppColors.navy,
      ),
    );
  }

  Future<void> _shareWhatsApp() async {
    try {
      final doc = pw.Document();
      const navy = PdfColor.fromInt(0xFF1E293B);
      const accent = PdfColor.fromInt(0xFF0EA5E9);
      const lightBg = PdfColor.fromInt(0xFFF8FAFC);

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(28),
          build: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.all(18),
                  decoration: const pw.BoxDecoration(
                    color: navy,
                    borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'RAPPORT DE MAINTENANCE',
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        _report.societeNom,
                        style: const pw.TextStyle(
                          color: accent,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 16),
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.all(14),
                  decoration: pw.BoxDecoration(
                    color: lightBg,
                    border: pw.Border.all(color: PdfColors.grey300),
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Machine : ${_report.machineNom}',
                        style: pw.TextStyle(
                          fontSize: 13,
                          fontWeight: pw.FontWeight.bold,
                          color: navy,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Type : ${_report.machineType}',
                        style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 16),
                pw.Text(
                  'Détails & Diagnostic IA',
                  style: pw.TextStyle(
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                    color: navy,
                  ),
                ),
                pw.Divider(color: accent, thickness: 1.5),
                pw.SizedBox(height: 8),
                pw.Text(
                  _report.toFormattedShareText(),
                  style: const pw.TextStyle(
                    fontSize: 11,
                    lineSpacing: 4,
                    color: PdfColors.grey900,
                  ),
                ),
                pw.Spacer(),
                pw.Divider(color: PdfColors.grey300),
                pw.Text(
                  'Généré automatiquement par ResiDry',
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
                ),
              ],
            );
          },
        ),
      );
      final bytes = await doc.save();
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'rapport_maintenance_${_report.machineNom.replaceAll(' ', '_')}.pdf',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Impossible de générer ou partager le PDF.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final needsStatusSync = widget.onApplyRecommendedStatus != null &&
        _report.recommendedStatus != _report.machineStatut;

    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: AppBar(
        title: Text(
          'Rapport • ${_report.machineNom}',
          style: const TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.bold,
            fontSize: 17,
          ),
        ),
        backgroundColor: AppColors.cream,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: 'Copier le rapport',
            onPressed: _copyReport,
            icon: const Icon(Icons.copy_rounded, color: AppColors.navy),
          ),
          IconButton(
            tooltip: 'Partager WhatsApp',
            onPressed: _shareWhatsApp,
            icon: const Icon(Icons.share_rounded, color: AppColors.navy),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 32),
        children: [
          _buildHeroCard(),
          const SizedBox(height: 16),

          _buildKpiGrid(),
          const SizedBox(height: 18),

          _buildExecutiveSummaryCard(),
          const SizedBox(height: 18),

          _buildSectionTitle(
            Icons.sensors_rounded,
            'Matrice Capteurs & Télémétrie IoT',
          ),
          const SizedBox(height: 10),
          ..._report.sensorDiagnostics.map(_buildSensorCard),
          const SizedBox(height: 18),

          _buildSectionTitle(
            Icons.psychology_rounded,
            'Causes Probables (Diagnostic IA)',
          ),
          const SizedBox(height: 10),
          ..._report.probableCauses.map(_buildCauseCard),
          const SizedBox(height: 18),

          _buildChecklistSection(),
          const SizedBox(height: 18),

          _buildPartsAndSafetySection(),
          const SizedBox(height: 18),

          if (needsStatusSync) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _severityColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () {
                  widget.onApplyRecommendedStatus!(_report.recommendedStatus);
                  setState(() {
                    _report = _report.copyWith(
                      machineStatut: _report.recommendedStatus,
                    );
                  });
                  AiMaintenanceReportService.instance.saveReport(_report);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Statut de "${_report.machineNom}" mis à jour : ${_report.recommendedStatus}',
                      ),
                      backgroundColor: AppColors.navy,
                    ),
                  );
                },
                icon: const Icon(Icons.build_circle_rounded),
                label: Text(
                  'Appliquer statut recommandé : ${_report.recommendedStatus}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],

          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _shareWhatsApp,
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                  label: const Text(
                    'WhatsApp Tech',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroCard() {
    final d = _report.generatedAt;
    final dateStr =
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.navy, Color(0xFF3B1F7A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _severityColor,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _report.severity,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _report.reportType,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              SizedBox(
                width: 82,
                height: 82,
                child: CustomPaint(
                  painter: _HealthRingPainter(
                    score: _report.healthScore,
                    ringColor: _report.healthScore >= 85
                        ? Colors.greenAccent
                        : _report.healthScore >= 65
                            ? Colors.amberAccent
                            : Colors.redAccent,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_report.healthScore}%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const Text(
                          'SANTÉ',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _report.machineNom,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_report.machineType} • ${_report.machineCapaciteKg.toStringAsFixed(0)} kg',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _report.severityLabel,
                      style: const TextStyle(
                        color: AppColors.cyan,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Indice de risque : ${_report.riskScore}/100',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: Colors.white24),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.store_rounded, color: Colors.white70, size: 14),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _report.societeNom,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ),
              Text(
                dateStr,
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildKpiGrid() {
    final items = [
      _kpiBox(
        'Durée intervention',
        '${_report.estimatedDowntimeMinutes} min',
        Icons.timer_outlined,
        AppColors.navy,
      ),
      _kpiBox(
        'Coût estimé',
        _report.estimatedCostTnd,
        Icons.payments_outlined,
        _aiColor,
      ),
      _kpiBox(
        'Durée vie (RUL)',
        '~${_report.estimatedRemainingLifeHours} h',
        Icons.hourglass_bottom_rounded,
        AppColors.cyan,
      ),
      _kpiBox(
        'Classe énergie',
        '${_report.energyEfficiencyRating} · ${_report.energyKwhPerKg.toStringAsFixed(2)}/kg',
        Icons.bolt_rounded,
        Colors.amber.shade800,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth < 520 ? 2 : 4;
        const spacing = 10.0;
        final width = (constraints.maxWidth - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final item in items) SizedBox(width: width, child: item),
          ],
        );
      },
    );
  }

  Widget _kpiBox(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExecutiveSummaryCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _aiColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: _aiColor, size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Synthèse Exécutive IA',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _report.executiveSummary,
            style: const TextStyle(
              fontSize: 13,
              height: 1.45,
              color: AppColors.ink,
            ),
          ),
          if (_report.aiInsights.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _aiColor.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.lightbulb_rounded, color: _aiColor, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _report.aiInsights,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Source : ${_report.generationSource}',
            style: const TextStyle(
              fontSize: 10,
              color: AppColors.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSensorCard(SensorDiagnostic diag) {
    final Color statusColor;
    switch (diag.status) {
      case 'CRITICAL':
        statusColor = Colors.red.shade600;
        break;
      case 'WARN':
        statusColor = Colors.orange.shade700;
        break;
      case 'OK':
      default:
        statusColor = Colors.green.shade600;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  diag.sensor,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: AppColors.navy,
                  ),
                ),
              ),
              Text(
                diag.value,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  diag.status,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Plage nominale : ${diag.nominalRange}',
            style: const TextStyle(fontSize: 11, color: AppColors.muted),
          ),
          const SizedBox(height: 4),
          Text(
            diag.analysis,
            style: const TextStyle(fontSize: 12, color: AppColors.ink),
          ),
        ],
      ),
    );
  }

  Widget _buildCauseCard(ProbableCause cause) {
    final color = cause.severity == 'HIGH'
        ? Colors.red.shade600
        : cause.severity == 'MEDIUM'
            ? Colors.orange.shade700
            : Colors.green.shade600;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  cause.component,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: AppColors.navy,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${cause.confidencePercent}% confiance',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: cause.confidencePercent.clamp(0, 100) / 100,
              minHeight: 6,
              backgroundColor: AppColors.line,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            cause.explanation,
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildChecklistSection() {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          Row(
            children: [
              const Icon(Icons.checklist_rounded, color: AppColors.navy, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Plan d’Intervention Technicien',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.navy,
                  ),
                ),
              ),
              Text(
                '${_report.completedStepsCount}/${_report.totalStepsCount}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: _aiColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: _report.checklistProgress,
              minHeight: 6,
              backgroundColor: AppColors.line,
              valueColor: const AlwaysStoppedAnimation<Color>(_aiColor),
            ),
          ),
          const SizedBox(height: 10),
          ..._report.checklist.map((item) {
            final pColor = item.priority == 'P1'
                ? Colors.red.shade600
                : item.priority == 'P2'
                    ? Colors.orange.shade700
                    : AppColors.cyan;
            return CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: _aiColor,
              value: item.done,
              onChanged: (checked) {
                if (checked != null) {
                  _toggleChecklistItem(item.id, checked);
                }
              },
              title: Text(
                item.action,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: item.done ? AppColors.muted : AppColors.navy,
                  decoration: item.done ? TextDecoration.lineThrough : null,
                ),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: pColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.priority,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: pColor,
                        ),
                      ),
                    ),
                    Text(
                      '${item.component} · ~${item.estimatedMinutes} min',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
      ),
    );
  }

  Widget _buildPartsAndSafetySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(
          Icons.inventory_2_outlined,
          'Pièces & Outillage Suggérés',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: _report.recommendedParts
              .map(
                (part) => Chip(
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: AppColors.line),
                  avatar: const Icon(
                    Icons.build_rounded,
                    size: 14,
                    color: AppColors.navy,
                  ),
                  label: Text(
                    part,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.navy,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.amber.shade50,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.amber.shade300),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.health_and_safety_rounded,
                    color: Colors.amber.shade900,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Consignes de Sécurité',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Colors.amber.shade900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ..._report.safetyPrecautions.map(
                (rule) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '• $rule',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.ink,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Prévention : ${_report.preventiveAdvice}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.amber.shade900,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSectionTitle(IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, color: AppColors.navy, size: 19),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
        ),
      ],
    );
  }
}

class _HealthRingPainter extends CustomPainter {
  const _HealthRingPainter({
    required this.score,
    required this.ringColor,
  });

  final int score;
  final Color ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 5;

    final trackPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7;

    final arcPaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 7;

    canvas.drawCircle(center, radius, trackPaint);
    final sweep = 2 * math.pi * (score.clamp(0, 100) / 100);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _HealthRingPainter oldDelegate) {
    return oldDelegate.score != score || oldDelegate.ringColor != ringColor;
  }
}
