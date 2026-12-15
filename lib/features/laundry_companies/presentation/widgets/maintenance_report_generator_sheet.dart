import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../../../core/services/ai_maintenance_report_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/models/machine.dart';
import '../../domain/models/maintenance_report.dart';
import '../../domain/models/societe_lavage.dart';

class MaintenanceReportGeneratorSheet extends StatefulWidget {
  const MaintenanceReportGeneratorSheet({
    super.key,
    required this.machine,
    this.societe,
    this.httpClient,
  });

  final Machine machine;
  final SocieteLavage? societe;
  final http.Client? httpClient;

  static Future<MaintenanceReport?> show(
    BuildContext context, {
    required Machine machine,
    SocieteLavage? societe,
    http.Client? httpClient,
  }) {
    return showModalBottomSheet<MaintenanceReport>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MaintenanceReportGeneratorSheet(
        machine: machine,
        societe: societe,
        httpClient: httpClient,
      ),
    );
  }

  @override
  State<MaintenanceReportGeneratorSheet> createState() =>
      _MaintenanceReportGeneratorSheetState();
}

class _MaintenanceReportGeneratorSheetState
    extends State<MaintenanceReportGeneratorSheet> {
  static const _aiColor = Color(0xFF7C3AED);

  final _notesController = TextEditingController();
  final Set<String> _selectedSymptoms = <String>{};
  String _reportType = 'Diagnostic complet';
  String _language = 'fr';
  bool _useExternalAi = true;
  bool _isGenerating = false;

  @override
  void initState() {
    super.initState();
    if (widget.machine.statut == 'Maintenance' ||
        widget.machine.statut == 'Hors service' ||
        widget.machine.santeIot < 75) {
      _reportType = 'Intervention urgence';
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    setState(() => _isGenerating = true);
    try {
      final report =
          await AiMaintenanceReportService.instance.generateMaintenanceReport(
        machine: widget.machine,
        societe: widget.societe,
        reportType: _reportType,
        symptoms: _selectedSymptoms.toList(),
        technicianNotes: _notesController.text.trim(),
        language: _language,
        useExternalAi: _useExternalAi,
        httpClient: widget.httpClient,
      );
      if (mounted) {
        Navigator.of(context).pop(report);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isGenerating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Erreur lors de la génération du rapport IA. Veuillez réessayer.',
            ),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.machine;
    final suggestedSymptoms =
        AiMaintenanceReportService.getSuggestedSymptomsForMachine(
      m,
      language: _language,
    );
    final isAlert = m.santeIot < 85 ||
        m.statut == 'Maintenance' ||
        m.statut == 'Hors service';

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Header
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [_aiColor, AppColors.navy],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Rapport Maintenance IA',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navy,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'POST /api/ai/generate-maintenance-report',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: _aiColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fermer',
                      onPressed: _isGenerating ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Machine Target Snapshot
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isAlert
                        ? Colors.orange.shade50
                        : AppColors.cream.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isAlert ? Colors.orange.shade300 : AppColors.line,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            m.type == 'Sèche-linge'
                                ? Icons.air_rounded
                                : m.type == 'Nettoyage Écologique'
                                    ? Icons.eco_rounded
                                    : Icons.local_laundry_service_rounded,
                            color: AppColors.navy,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${m.nom} (${m.type})',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: AppColors.navy,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: Text(
                              m.statut,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.navy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _miniMetric(
                            Icons.monitor_heart_rounded,
                            'IoT ${m.santeIot}%',
                            m.santeIot >= 85
                                ? Colors.green.shade700
                                : Colors.orange.shade800,
                          ),
                          _miniMetric(
                            Icons.device_thermostat_rounded,
                            '${m.temperatureC.toStringAsFixed(1)}°C',
                            AppColors.navy,
                          ),
                          _miniMetric(
                            Icons.vibration_rounded,
                            '${m.vibrationLevel.toStringAsFixed(1)} m/s²',
                            m.vibrationLevel >= 1.8
                                ? Colors.red.shade700
                                : AppColors.navy,
                          ),
                          _miniMetric(
                            Icons.bolt_rounded,
                            '${m.consommationKwh.toStringAsFixed(1)} kWh',
                            Colors.amber.shade900,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Audit Type
                const Text(
                  'TYPE D’AUDIT TECHNIQUE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    'Diagnostic complet',
                    'Maintenance préventive',
                    'Intervention urgence',
                  ].map((type) {
                    final selected = _reportType == type;
                    return ChoiceChip(
                      label: Text(
                        type,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              selected ? FontWeight.bold : FontWeight.w500,
                          color: selected ? Colors.white : AppColors.navy,
                        ),
                      ),
                      selected: selected,
                      selectedColor: _aiColor,
                      backgroundColor: Colors.white,
                      side: BorderSide(
                        color: selected ? _aiColor : AppColors.line,
                      ),
                      onSelected: _isGenerating
                          ? null
                          : (ok) {
                              if (ok) setState(() => _reportType = type);
                            },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),

                // Language & AI Cloud toggle
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        children: [
                          const Text(
                            'Langue :',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                          ChoiceChip(
                            label: const Text('FR', style: TextStyle(fontSize: 11)),
                            selected: _language == 'fr',
                            selectedColor: AppColors.navy,
                            labelStyle: TextStyle(
                              color: _language == 'fr' ? Colors.white : AppColors.navy,
                              fontWeight: FontWeight.bold,
                            ),
                            onSelected: _isGenerating
                                ? null
                                : (_) => setState(() {
                                      _language = 'fr';
                                      _selectedSymptoms.clear();
                                    }),
                          ),
                          ChoiceChip(
                            label: const Text('EN', style: TextStyle(fontSize: 11)),
                            selected: _language == 'en',
                            selectedColor: AppColors.navy,
                            labelStyle: TextStyle(
                              color: _language == 'en' ? Colors.white : AppColors.navy,
                              fontWeight: FontWeight.bold,
                            ),
                            onSelected: _isGenerating
                                ? null
                                : (_) => setState(() {
                                      _language = 'en';
                                      _selectedSymptoms.clear();
                                    }),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'IA Cloud',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.muted,
                            ),
                          ),
                          Switch.adaptive(
                            value: _useExternalAi,
                            activeTrackColor: _aiColor,
                            onChanged: _isGenerating
                                ? null
                                : (val) => setState(() => _useExternalAi = val),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Machine-specific symptoms
                Text(
                  'SYMPTÔMES OBSERVÉS (${m.type.toUpperCase()})',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: suggestedSymptoms.map((symptom) {
                    final selected = _selectedSymptoms.contains(symptom);
                    return FilterChip(
                      label: Text(
                        symptom,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              selected ? FontWeight.bold : FontWeight.w500,
                          color: selected ? AppColors.navy : AppColors.muted,
                        ),
                      ),
                      selected: selected,
                      selectedColor: AppColors.cyan.withValues(alpha: 0.2),
                      checkmarkColor: AppColors.navy,
                      backgroundColor: Colors.white,
                      side: BorderSide(
                        color: selected ? AppColors.cyan : AppColors.line,
                      ),
                      onSelected: _isGenerating
                          ? null
                          : (checked) {
                              setState(() {
                                if (checked) {
                                  _selectedSymptoms.add(symptom);
                                } else {
                                  _selectedSymptoms.remove(symptom);
                                }
                              });
                            },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),

                // Technician Notes
                TextField(
                  controller: _notesController,
                  enabled: !_isGenerating,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'Notes du technicien (optionnel)',
                    hintText:
                        'Ex: Bruit inhabituel à l’essorage, code E04...',
                    labelStyle: const TextStyle(
                      fontSize: 13,
                      color: AppColors.muted,
                    ),
                    prefixIcon: const Icon(
                      Icons.engineering_rounded,
                      color: AppColors.navy,
                    ),
                    filled: true,
                    fillColor: AppColors.cream.withValues(alpha: 0.5),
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
                const SizedBox(height: 18),

                if (_isGenerating) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _aiColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _aiColor.withValues(alpha: 0.3)),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: _aiColor,
                              ),
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Analyse IA des capteurs et génération du rapport...',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.navy,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 10),
                        LinearProgressIndicator(
                          color: _aiColor,
                          backgroundColor: Colors.white,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Submit CTA
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _aiColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        vertical: 14,
                        horizontal: 16,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _isGenerating ? null : _generate,
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: Text(
                      _isGenerating
                          ? 'Génération en cours...'
                          : 'Générer le Rapport de Maintenance IA',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniMetric(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
