import 'package:flutter/material.dart';
import '../../../../core/services/ai_maintenance_report_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/models/machine.dart';
import '../../domain/models/maintenance_report.dart';
import '../../domain/models/societe_lavage.dart';
import '../widgets/maintenance_report_generator_sheet.dart';
import '../widgets/programme_selector_sheet.dart';
import 'maintenance_report_page.dart';

class MachineDetailPage extends StatefulWidget {
  const MachineDetailPage({
    super.key,
    required this.machine,
    required this.onMachineUpdated,
    this.societe,
  });

  final Machine machine;
  final ValueChanged<Machine> onMachineUpdated;
  final SocieteLavage? societe;

  @override
  State<MachineDetailPage> createState() => _MachineDetailPageState();
}

class _MachineDetailPageState extends State<MachineDetailPage> {
  static const _aiColor = Color(0xFF7C3AED);

  late Machine _machine;
  List<MaintenanceReport> _reports = const [];

  @override
  void initState() {
    super.initState();
    _machine = widget.machine;
    _reports = AiMaintenanceReportService.instance
        .getCachedReportsForMachine(_machine.id);
    _loadReports();
  }

  Future<void> _loadReports() async {
    final loaded = await AiMaintenanceReportService.instance
        .getReportsForMachine(_machine.id);
    if (!mounted) return;
    setState(() {
      _reports = loaded;
    });
  }

  Future<void> _openGenerateReportSheet() async {
    final report = await MaintenanceReportGeneratorSheet.show(
      context,
      machine: _machine,
      societe: widget.societe,
    );
    if (report == null || !mounted) return;

    await _loadReports();
    if (!mounted) return;
    await _openReportDetail(report);
  }

  Future<void> _openReportDetail(MaintenanceReport report) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MaintenanceReportPage(
          report: report,
          onApplyRecommendedStatus: (newStatus) {
            final updated = _machine.copyWith(
              statut: newStatus,
              progressionCycle: newStatus == 'En cycle' ? 0.2 : 0.0,
              tempsRestantMinutes: newStatus == 'En cycle' ? 30 : 0,
            );
            setState(() => _machine = updated);
            widget.onMachineUpdated(updated);
          },
          onReportChanged: (_) => _loadReports(),
        ),
      ),
    );
    if (mounted) {
      await _loadReports();
    }
  }

  void _toggleCycle() {
    final isRunning = _machine.statut == 'En cycle';
    if (isRunning) {
      final updated = _machine.copyWith(
        statut: 'Disponible',
        progressionCycle: 0.0,
        tempsRestantMinutes: 0,
        programmeActuel: null,
      );

      setState(() => _machine = updated);
      widget.onMachineUpdated(updated);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cycle arrêté avec succès. Machine disponible.'),
          backgroundColor: Colors.green,
        ),
      );
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => ProgrammeSelectorSheet(
          machine: _machine,
          onProgrammeSelected: (programme) {
            final nouvelleConso = _machine.consommationKwh + programme.consommationKwh;
            final updated = _machine.copyWith(
              statut: 'En cycle',
              progressionCycle: 0.1,
              tempsRestantMinutes: programme.dureeMinutes,
              temperatureC: programme.temperatureC,
              consommationKwh: double.parse(nouvelleConso.toStringAsFixed(2)),
              programmeActuel: programme.nom,
            );

            setState(() => _machine = updated);
            widget.onMachineUpdated(updated);

            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Programme "${programme.nom}" lancé ! (+${programme.consommationKwh} kWh)'),
                backgroundColor: programme.couleur,
              ),
            );
          },
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRunning = _machine.statut == 'En cycle';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _machine.nom,
          style: const TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: AppColors.cream,
        surfaceTintColor: Colors.transparent,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Machine Status Header Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.cyan.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          _machine.type == 'Sèche-linge'
                              ? Icons.air_rounded
                              : Icons.local_laundry_service_rounded,
                          color: AppColors.navy,
                          size: 32,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _machine.nom,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: AppColors.navy,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_machine.type} • Capacité: ${_machine.capaciteKg.toStringAsFixed(0)} kg • ID: ${_machine.id}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isRunning
                              ? AppColors.cyan.withValues(alpha: 0.15)
                              : Colors.green.shade50,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          _machine.statut,
                          style: TextStyle(
                            color: isRunning ? AppColors.navy : Colors.green.shade700,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (isRunning) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.cyan.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.tune_rounded, size: 16, color: AppColors.cyan),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Programme actif : ${_machine.programmeActuel ?? "Standard"}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.navy,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Progression du cycle actuel',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.navy,
                          ),
                        ),
                        Text(
                          '${(_machine.progressionCycle * 100).toInt()}% (${_machine.tempsRestantMinutes} min restantes)',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppColors.cyan,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: _machine.progressionCycle,
                        minHeight: 10,
                        backgroundColor: AppColors.line,
                        valueColor: const AlwaysStoppedAnimation<Color>(AppColors.cyan),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),

            // IoT Live Sensors Dashboard
            const Text(
              'Télémétrie IoT & Capteurs',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 12),

            GridView.count(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.32,
              children: [
                _sensorCard(
                  'Température',
                  '${_machine.temperatureC.toStringAsFixed(1)} °C',
                  Icons.device_thermostat_rounded,
                  Colors.orange.shade700,
                ),
                _sensorCard(
                  'Vibration',
                  '${_machine.vibrationLevel.toStringAsFixed(1)} m/s²',
                  Icons.vibration_rounded,
                  Colors.indigo.shade600,
                ),
                _sensorCard(
                  'Énergie (kWh)',
                  '${_machine.consommationKwh.toStringAsFixed(1)} kWh',
                  Icons.bolt_rounded,
                  Colors.amber.shade800,
                ),
                _sensorCard(
                  'Santé IoT',
                  '${_machine.santeIot}%',
                  Icons.monitor_heart_rounded,
                  Colors.green.shade700,
                ),
              ],
            ),
            const SizedBox(height: 24),

            // AI Maintenance Studio Card
            _buildAiMaintenanceCard(),
            const SizedBox(height: 20),

            // Controls section
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Commandes à distance (IoT)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Envoyez des instructions directement à l’équipement connecté.',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isRunning ? Colors.amber.shade900 : AppColors.navy,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _toggleCycle,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isRunning ? Icons.stop_rounded : Icons.play_arrow_rounded,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              isRunning ? 'Interrompre le cycle' : 'Démarrer le cycle de lavage',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            _buildReportsHistorySection(),
          ],
        ),
      ),
    );
  }

  Widget _buildAiMaintenanceCard() {
    final needsAttention = _machine.santeIot < 85 ||
        _machine.statut == 'Maintenance' ||
        _machine.statut == 'Hors service' ||
        _machine.vibrationLevel >= 1.8;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_aiColor, AppColors.navy],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: _aiColor.withValues(alpha: 0.22),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Diagnostic & Rapport IA',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      needsAttention
                          ? 'Anomalie ou révision détectée — audit conseillé'
                          : 'Audit prédictif adapté à ce ${_machine.type}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Analyse en temps réel de la télémétrie IoT (${_machine.santeIot}%), des vibrations et de la consommation kWh pour générer un plan d’intervention technicien.',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: _aiColor,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _openGenerateReportSheet,
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: const Text(
                'Générer Rapport de Maintenance IA',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReportsHistorySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.history_rounded, color: AppColors.navy, size: 20),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Historique des Rapports IA',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.navy,
                ),
              ),
            ),
            if (_reports.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _aiColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${_reports.length}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: _aiColor,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (_reports.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
            ),
            child: const Text(
              'Aucun rapport généré pour cette machine. Lancez un diagnostic IA ci-dessus pour obtenir un rapport complet.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          )
        else
          ..._reports.map((report) {
            final sevColor = report.severity == 'CRITIQUE'
                ? Colors.red.shade600
                : report.severity == 'URGENT'
                    ? Colors.deepOrange.shade600
                    : report.severity == 'SURVEILLANCE'
                        ? Colors.amber.shade800
                        : Colors.green.shade700;
            final dt = report.generatedAt;
            final stamp =
                '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} '
                '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 10),
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppColors.line),
              ),
              child: ListTile(
                onTap: () => _openReportDetail(report),
                leading: CircleAvatar(
                  backgroundColor: sevColor.withValues(alpha: 0.12),
                  child: Text(
                    '${report.healthScore}%',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: sevColor,
                    ),
                  ),
                ),
                title: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: sevColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        report.severity,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: sevColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        report.reportType,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '$stamp • ${report.completedStepsCount}/${report.totalStepsCount} étapes • ${report.estimatedCostTnd}',
                    style: const TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                ),
                trailing: IconButton(
                  tooltip: 'Supprimer rapport',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.redAccent,
                    size: 20,
                  ),
                  onPressed: () async {
                    await AiMaintenanceReportService.instance
                        .deleteReport(report.reportId);
                    await _loadReports();
                  },
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _sensorCard(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
