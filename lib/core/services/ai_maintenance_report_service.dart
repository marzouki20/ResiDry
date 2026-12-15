import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../database/database.dart';
import '../../features/laundry_companies/domain/models/machine.dart';
import '../../features/laundry_companies/domain/models/maintenance_report.dart';
import '../../features/laundry_companies/domain/models/societe_lavage.dart';

class _MachineEngineeringProfile {
  final String canonicalType;
  final double tempIdleWarn;
  final double tempCycleMax;
  final double vibWarn;
  final double vibCrit;
  final double kwhPerKgWarn;
  final double kwhPerKgCrit;
  final int minCostTnd;
  final int maxCostTnd;
  final List<String> defaultComponents;
  final List<String> safetyFr;
  final List<String> safetyEn;

  const _MachineEngineeringProfile({
    required this.canonicalType,
    required this.tempIdleWarn,
    required this.tempCycleMax,
    required this.vibWarn,
    required this.vibCrit,
    required this.kwhPerKgWarn,
    required this.kwhPerKgCrit,
    required this.minCostTnd,
    required this.maxCostTnd,
    required this.defaultComponents,
    required this.safetyFr,
    required this.safetyEn,
  });
}

class AiMaintenanceReportService {
  AiMaintenanceReportService._();
  static final AiMaintenanceReportService instance =
      AiMaintenanceReportService._();

  static const String _envApiBaseUrl = String.fromEnvironment(
    'AI_API_BASE_URL',
    defaultValue: '',
  );

  String? _customApiBaseUrl;
  final List<MaintenanceReport> _memoryReports = <MaintenanceReport>[];
  bool skipDatabaseForTesting = false;

  String get apiBaseUrl {
    if (_customApiBaseUrl != null && _customApiBaseUrl!.trim().isNotEmpty) {
      return _customApiBaseUrl!.trim().replaceAll(RegExp(r'/+$'), '');
    }
    if (_envApiBaseUrl.trim().isNotEmpty) {
      return _envApiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    }
    try {
      if (Platform.isAndroid) {
        return 'http://10.0.2.2:8000';
      }
    } catch (_) {}
    return 'http://127.0.0.1:8000';
  }

  void setApiBaseUrl(String? url) {
    _customApiBaseUrl = url;
  }

  Uri get generateReportEndpoint =>
      Uri.parse('$apiBaseUrl/api/ai/generate-maintenance-report');

  static List<String> getSuggestedSymptomsForMachine(
    Machine machine, {
    String language = 'fr',
  }) {
    final profile = _resolveProfile(machine.type);
    final isEn = language.toLowerCase().startsWith('en');
    switch (profile.canonicalType) {
      case 'Sèche-linge':
        return isEn
            ? const [
                'Extended drying time',
                'Exhaust duct overheating',
                'Lint filter clogged',
                'Belt / pulley noise',
                'Inaccurate moisture sensor',
              ]
            : const [
                'Séchage trop long',
                'Surchauffe conduit / air',
                'Peluches / filtre obstrué',
                'Bruit courroie / galet',
                'Sonde humidité imprécise',
              ];
      case 'Nettoyage Écologique':
        return isEn
            ? const [
                'Low steam pressure',
                'Clogged micro-nozzles',
                'Dosing pump fault',
                'Hard water / scaling',
                'VOC filter odor',
              ]
            : const [
                'Pression vapeur faible',
                'Buses encrassées',
                'Défaut pompe doseuse',
                'Eau non déminéralisée',
                'Odeur / filtre COV',
              ];
      case 'Lave-linge':
      default:
        return isEn
            ? const [
                'High spin vibration',
                'Door gasket leak',
                'Slow or blocked drain',
                'Insufficient heating',
                'Drum bearing noise',
              ]
            : const [
                'Vibrations fortes à l\'essorage',
                'Fuite porte / hublot',
                'Vidange lente ou bloquée',
                'Chauffe insuffisante',
                'Bruit roulements tambour',
              ];
    }
  }

  /// Calls `POST /api/ai/generate-maintenance-report` on the backend API
  /// and automatically falls back to on-device AI / predictive diagnostics
  /// if the server is unreachable or running standalone.
  Future<MaintenanceReport> generateMaintenanceReport({
    required Machine machine,
    SocieteLavage? societe,
    String reportType = 'Diagnostic complet',
    List<String> symptoms = const [],
    String technicianNotes = '',
    String language = 'fr',
    bool useExternalAi = true,
    bool persist = true,
    http.Client? httpClient,
  }) async {
    final client = httpClient ?? http.Client();
    final shouldCloseClient = httpClient == null;
    final cleanLang = language.toLowerCase().startsWith('en') ? 'en' : 'fr';

    final requestBody = {
      'machine': machine.toMap(),
      'societe': {
        'id': societe?.id ?? machine.societeId,
        'nom': societe?.nom ?? 'Atelier Partenaire ResiDry',
        'adresse': societe?.adresse ?? '',
        'iotHealthScore': societe?.iotHealthScore ?? machine.santeIot,
      },
      'reportType': reportType,
      'symptoms': symptoms,
      'technicianNotes': technicianNotes.trim(),
      'language': cleanLang,
      'useExternalAi': useExternalAi,
    };

    try {
      // 1. Primary path: POST /api/ai/generate-maintenance-report
      try {
        final response = await client
            .post(
              generateReportEndpoint,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode(requestBody),
            )
            .timeout(const Duration(seconds: 3));

        if (response.statusCode == 200 && response.body.trim().isNotEmpty) {
          final decoded = jsonDecode(response.body) as Map<String, dynamic>;
          final report = MaintenanceReport.fromJson(decoded);
          if (persist) {
            await saveReport(report);
          }
          return report;
        }
      } catch (_) {
        // Backend server not reachable; proceed cleanly to hybrid fallback.
      }

      // 2. Hybrid fallback: Compute full machine-specific diagnostic report
      //    and optionally enrich narrative via Pollinations AI.
      final report = await _buildLocalDiagnosticReport(
        machine: machine,
        societe: societe,
        reportType: reportType,
        symptoms: symptoms,
        technicianNotes: technicianNotes.trim(),
        language: cleanLang,
        useExternalAi: useExternalAi,
        client: client,
      );

      if (persist) {
        await saveReport(report);
      }
      return report;
    } finally {
      if (shouldCloseClient) {
        client.close();
      }
    }
  }

  Future<void> saveReport(MaintenanceReport report) async {
    _memoryReports.removeWhere((r) => r.reportId == report.reportId);
    _memoryReports.insert(0, report);
    if (skipDatabaseForTesting) return;
    try {
      await AppDatabase.instance.saveMaintenanceReport(report);
    } catch (_) {
      // Safe fallback in isolated widget tests without SQLite plugin setup.
    }
  }

  List<MaintenanceReport> getCachedReportsForMachine(String machineId) {
    final list =
        _memoryReports.where((r) => r.machineId == machineId).toList()
          ..sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
    return list;
  }

  Future<List<MaintenanceReport>> getReportsForMachine(String machineId) async {
    final merged = <String, MaintenanceReport>{};
    if (!skipDatabaseForTesting) {
      try {
        final dbReports =
            await AppDatabase.instance.getMaintenanceReportsForMachine(machineId);
        for (final r in dbReports) {
          merged[r.reportId] = r;
        }
      } catch (_) {}
    }
    for (final r in _memoryReports.where((r) => r.machineId == machineId)) {
      merged.putIfAbsent(r.reportId, () => r);
    }
    final list = merged.values.toList()
      ..sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
    return list;
  }

  Future<void> deleteReport(String reportId) async {
    _memoryReports.removeWhere((r) => r.reportId == reportId);
    if (skipDatabaseForTesting) return;
    try {
      await AppDatabase.instance.deleteMaintenanceReport(reportId);
    } catch (_) {}
  }

  Future<MaintenanceReport> _buildLocalDiagnosticReport({
    required Machine machine,
    required SocieteLavage? societe,
    required String reportType,
    required List<String> symptoms,
    required String technicianNotes,
    required String language,
    required bool useExternalAi,
    required http.Client client,
  }) async {
    final profile = _resolveProfile(machine.type);
    final isRunning = machine.statut == 'En cycle';
    final cap = machine.capaciteKg <= 0 ? 15.0 : machine.capaciteKg;
    final kwhPerKg = double.parse((machine.consommationKwh / cap).toStringAsFixed(2));
    final sante = machine.santeIot.clamp(0, 100);
    final isEn = language == 'en';

    final diagnostics = <SensorDiagnostic>[];
    var sensorPenalty = 0;
    var tempIssue = false;
    var vibIssue = false;
    var energyIssue = false;
    var iotIssue = sante < 88 ||
        machine.statut == 'Maintenance' ||
        machine.statut == 'Hors service';

    // Temperature
    final tempWarn = isRunning ? profile.tempCycleMax : profile.tempIdleWarn;
    String tempStatus = 'OK';
    String tempMsg = isEn
        ? 'Thermal behavior nominal for ${profile.canonicalType} (${machine.temperatureC.toStringAsFixed(1)}°C).'
        : 'Plage thermique nominale pour ${profile.canonicalType} (${machine.temperatureC.toStringAsFixed(1)}°C).';
    if (machine.temperatureC > profile.tempCycleMax + 5 ||
        (!isRunning && machine.temperatureC > profile.tempIdleWarn + 10)) {
      tempStatus = 'CRITICAL';
      tempIssue = true;
      sensorPenalty += 22;
      tempMsg = isEn
          ? 'Overheating detected (${machine.temperatureC.toStringAsFixed(1)}°C) while status is ${machine.statut}.'
          : 'Surchauffe détectée (${machine.temperatureC.toStringAsFixed(1)}°C) pour l\'état « ${machine.statut} ».';
    } else if (machine.temperatureC > tempWarn ||
        (isRunning && machine.temperatureC < 18.0)) {
      tempStatus = 'WARN';
      tempIssue = true;
      sensorPenalty += 10;
      tempMsg = isEn
          ? 'Thermal drift (${machine.temperatureC.toStringAsFixed(1)}°C) — inspect NTC probe and heating loop.'
          : 'Dérive thermique (${machine.temperatureC.toStringAsFixed(1)}°C) — contrôle sonde NTC/chauffe conseillé.';
    }
    diagnostics.add(
      SensorDiagnostic(
        sensor: isEn ? 'Temperature' : 'Température',
        value: '${machine.temperatureC.toStringAsFixed(1)} °C',
        nominalRange: isRunning
            ? '18 - ${tempWarn.toStringAsFixed(0)} °C'
            : '15 - ${profile.tempIdleWarn.toStringAsFixed(0)} °C',
        status: tempStatus,
        analysis: tempMsg,
      ),
    );

    // Vibration
    String vibStatus = 'OK';
    String vibMsg = isEn
        ? 'Mechanical stability optimal (${machine.vibrationLevel.toStringAsFixed(1)} m/s²).'
        : 'Stabilité mécanique optimale (${machine.vibrationLevel.toStringAsFixed(1)} m/s²).';
    if (machine.vibrationLevel >= profile.vibCrit) {
      vibStatus = 'CRITICAL';
      vibIssue = true;
      sensorPenalty += 25;
      vibMsg = isEn
          ? 'Excessive vibration (${machine.vibrationLevel.toStringAsFixed(1)} m/s² ≥ ${profile.vibCrit} m/s²) — mechanical wear risk.'
          : 'Vibrations excessives (${machine.vibrationLevel.toStringAsFixed(1)} m/s² ≥ ${profile.vibCrit} m/s²) — risque mécanique.';
    } else if (machine.vibrationLevel >= profile.vibWarn) {
      vibStatus = 'WARN';
      vibIssue = true;
      sensorPenalty += 12;
      vibMsg = isEn
          ? 'Elevated vibration (${machine.vibrationLevel.toStringAsFixed(1)} m/s²) — monitor balancing and bearings.'
          : 'Vibrations modérées (${machine.vibrationLevel.toStringAsFixed(1)} m/s²) — équilibrage/paliers à surveiller.';
    }
    diagnostics.add(
      SensorDiagnostic(
        sensor: isEn ? 'Vibration' : 'Vibrations',
        value: '${machine.vibrationLevel.toStringAsFixed(1)} m/s²',
        nominalRange: '0.0 - ${profile.vibWarn.toStringAsFixed(1)} m/s²',
        status: vibStatus,
        analysis: vibMsg,
      ),
    );

    // Energy
    String energyStatus = 'OK';
    String energyMsg = isEn
        ? 'Energy consumption within optimal envelope (${machine.consommationKwh.toStringAsFixed(1)} kWh · ${kwhPerKg.toStringAsFixed(2)} kWh/kg).'
        : 'Consommation maîtrisée (${machine.consommationKwh.toStringAsFixed(1)} kWh · ${kwhPerKg.toStringAsFixed(2)} kWh/kg).';
    if (kwhPerKg >= profile.kwhPerKgCrit) {
      energyStatus = 'CRITICAL';
      energyIssue = true;
      sensorPenalty += 16;
      energyMsg = isEn
          ? 'High energy draw (${machine.consommationKwh.toStringAsFixed(1)} kWh, ${kwhPerKg.toStringAsFixed(2)} kWh/kg).'
          : 'Surconsommation énergétique (${machine.consommationKwh.toStringAsFixed(1)} kWh, ${kwhPerKg.toStringAsFixed(2)} kWh/kg) — encrassement probable.';
    } else if (kwhPerKg >= profile.kwhPerKgWarn) {
      energyStatus = 'WARN';
      energyIssue = true;
      sensorPenalty += 8;
      energyMsg = isEn
          ? 'Slightly degraded energy efficiency (${kwhPerKg.toStringAsFixed(2)} kWh/kg).'
          : 'Rendement énergétique légèrement dégradé (${kwhPerKg.toStringAsFixed(2)} kWh/kg).';
    }
    diagnostics.add(
      SensorDiagnostic(
        sensor: isEn ? 'Energy / Efficiency' : 'Énergie / Rendement',
        value:
            '${machine.consommationKwh.toStringAsFixed(1)} kWh (${kwhPerKg.toStringAsFixed(2)}/kg)',
        nominalRange: '≤ ${profile.kwhPerKgWarn.toStringAsFixed(2)} kWh/kg',
        status: energyStatus,
        analysis: energyMsg,
      ),
    );

    // IoT Health
    String iotStatus = 'OK';
    String iotMsg = isEn
        ? 'IoT telemetry healthy ($sante%) with stable signal.'
        : 'Télémétrie IoT saine ($sante%) avec signal stable.';
    if (sante < 70 || machine.statut == 'Hors service') {
      iotStatus = 'CRITICAL';
      sensorPenalty += 25;
      iotMsg = isEn
          ? 'Critical IoT health ($sante%) — preventive shutdown & overhaul required.'
          : 'Indice IoT critique ($sante%) — arrêt préventif et révision requis.';
    } else if (sante < 88 || machine.statut == 'Maintenance') {
      iotStatus = 'WARN';
      sensorPenalty += 12;
      iotMsg = isEn
          ? 'Degraded IoT health ($sante%) — scheduled maintenance recommended.'
          : 'Indice IoT en baisse ($sante%) — maintenance planifiée recommandée.';
    }
    diagnostics.add(
      SensorDiagnostic(
        sensor: isEn ? 'IoT Health' : 'Santé IoT',
        value: '$sante%',
        nominalRange: '88 - 100%',
        status: iotStatus,
        analysis: iotMsg,
      ),
    );

    final symptomTags = _extractSymptomTags(symptoms, technicianNotes);
    final symptomPenalty =
        min(24, symptoms.length * 7 + (technicianNotes.isNotEmpty ? 6 : 0));

    var rawRisk =
        (100 - sante) * 0.85 + sensorPenalty * 0.65 + symptomPenalty;
    if (diagnostics.any((d) => d.status == 'CRITICAL')) {
      rawRisk = max(rawRisk, 62);
    }
    if (machine.statut == 'Hors service') {
      rawRisk = max(rawRisk, 90);
    } else if (machine.statut == 'Maintenance') {
      rawRisk = max(rawRisk, 68);
    }
    final riskScore = rawRisk.round().clamp(5, 99);
    final effectiveHealth =
        (sante - sensorPenalty * 0.25 - symptomPenalty * 0.25)
            .round()
            .clamp(5, 100);

    late final String severity;
    late final String severityLabel;
    late final String recommendedStatus;
    late final int nextInspectionDays;
    late final int rulHours;

    if (riskScore >= 80 || machine.statut == 'Hors service') {
      severity = 'CRITIQUE';
      severityLabel = isEn
          ? 'Immediate Shutdown & Repair'
          : 'Arrêt & Intervention Immédiate';
      recommendedStatus = 'Hors service';
      nextInspectionDays = 0;
      rulHours = max(8, (100 - riskScore) * 2);
    } else if (riskScore >= 55 || machine.statut == 'Maintenance') {
      severity = 'URGENT';
      severityLabel = isEn
          ? 'Priority Maintenance Required'
          : 'Maintenance Prioritaire Requise';
      recommendedStatus = 'Maintenance';
      nextInspectionDays = 2;
      rulHours = max(40, (100 - riskScore) * 6);
    } else if (riskScore >= 30) {
      severity = 'SURVEILLANCE';
      severityLabel = isEn
          ? 'Preventive Inspection Advised'
          : 'Contrôle Préventif Conseillé';
      recommendedStatus =
          machine.statut == 'Hors service' ? 'Maintenance' : machine.statut;
      nextInspectionDays = 10;
      rulHours = max(180, (100 - riskScore) * 12);
    } else {
      severity = 'NOMINAL';
      severityLabel = isEn ? 'Equipment Optimal' : 'Équipement Opérationnel';
      recommendedStatus =
          machine.statut == 'En cycle' ? 'En cycle' : 'Disponible';
      nextInspectionDays = 30;
      rulHours = max(480, (100 - riskScore) * 18);
    }

    final causes = <ProbableCause>[];
    final checklist = <MaintenanceActionItem>[];
    final parts = <String>[];

    final hasVib = vibIssue || symptomTags.contains('vibration');
    final hasTemp = tempIssue || symptomTags.contains('temperature');
    final hasEnergy = energyIssue || symptomTags.contains('energy');

    if (profile.canonicalType == 'Lave-linge') {
      if (hasVib) {
        causes.add(
          ProbableCause(
            component: 'Roulements tambour & amortisseurs',
            confidencePercent: 88,
            severity: 'HIGH',
            explanation: isEn
                ? 'Bearing wear or damper fatigue causing spin-cycle vibration spikes.'
                : 'Usure des paliers ou déséquilibre des amortisseurs entraînant une hausse vibratoire à l\'essorage.',
          ),
        );
        checklist.add(
          MaintenanceActionItem(
            id: 'chk-1',
            priority: 'P1',
            component: 'Ensemble tambour / suspension',
            action: isEn
                ? 'Inspect drum axial play, check shock absorbers, and verify counterweight torque.'
                : 'Contrôler le jeu axial du tambour, inspecter les 2 amortisseurs et vérifier le serrage des contrepoids.',
            estimatedMinutes: 25,
          ),
        );
        parts.addAll(['Kit roulements SKF tambour', 'Paire d\'amortisseurs de cuve']);
      }
      if (hasTemp || hasEnergy) {
        causes.add(
          ProbableCause(
            component: 'Résistance chauffante & sonde NTC',
            confidencePercent: 84,
            severity: 'MEDIUM',
            explanation: isEn
                ? 'Limescale buildup on heating element slowing warm-up and raising kWh draw.'
                : 'Dépôt de tartre sur le thermoplongeur allongeant la chauffe et augmentant la consommation kWh.',
          ),
        );
        checklist.add(
          MaintenanceActionItem(
            id: 'chk-2',
            priority: 'P2',
            component: 'Circuit thermique',
            action: isEn
                ? 'Test heater resistance (20-30 Ω) and NTC sensor curve, then run descaling flush.'
                : 'Mesurer la résistance du thermoplongeur (20-30 Ω) et la sonde NTC, puis lancer un cycle détartrant.',
            estimatedMinutes: 20,
          ),
        );
        parts.addAll(['Sonde de température NTC', 'Cartouche détartrant industriel']);
      }
      if (symptomTags.contains('drain') || iotIssue) {
        causes.add(
          ProbableCause(
            component: 'Pompe de vidange & électrovanne',
            confidencePercent: 79,
            severity: 'MEDIUM',
            explanation: isEn
                ? 'Partial drain filter obstruction or level sensor drift impacting wash cycles.'
                : 'Obstruction partielle du filtre de pompe ou défaillance du capteur de niveau impactant le cycle.',
          ),
        );
        checklist.add(
          MaintenanceActionItem(
            id: 'chk-3',
            priority: severity == 'URGENT' || severity == 'CRITIQUE' ? 'P1' : 'P2',
            component: 'Circuit hydraulique',
            action: isEn
                ? 'Clean drain pump trap and rinse water inlet mesh strainers.'
                : 'Nettoyer le piège à objets de la pompe de vidange et vérifier les filtres tamis d\'arrivée d\'eau.',
            estimatedMinutes: 15,
          ),
        );
        parts.add('Turbine pompe de vidange');
      }
      if (symptomTags.contains('door')) {
        checklist.add(
          MaintenanceActionItem(
            id: 'chk-4',
            priority: 'P1',
            component: 'Hublot & étanchéité',
            action: isEn
                ? 'Inspect door boot gasket for tears and test door interlock latch.'
                : 'Inspecter le joint manchette de hublot et tester le verrouillage électromécanique de porte.',
            estimatedMinutes: 15,
          ),
        );
        parts.add('Manchette joint hublot');
      }
    } else if (profile.canonicalType == 'Sèche-linge') {
      if (hasTemp || hasEnergy || symptomTags.contains('airflow') || iotIssue) {
        causes.add(
          ProbableCause(
            component: 'Condenseur & circuit d\'extraction d\'air',
            confidencePercent: 91,
            severity: 'HIGH',
            explanation: isEn
                ? 'Lint buildup restricting airflow, causing thermal inefficiency and extended drying cycles.'
                : 'Accumulation de peluches réduisant le débit d\'air chaud et rallongeant le temps de séchage.',
          ),
        );
        checklist.add(
          MaintenanceActionItem(
            id: 'chk-1',
            priority: 'P1',
            component: 'Flux d\'air & condenseur',
            action: isEn
                ? 'Deep-clean lint housing, flush condenser fins, and clear exhaust air duct.'
                : 'Aspirer en profondeur le logement filtre à peluches, rincer le condenseur et nettoyer le conduit d\'air.',
            estimatedMinutes: 25,
          ),
        );
        parts.addAll(['Filtre condenseur haute densité', 'Thermostat sécurité Klixon']);
      }
      if (hasVib || iotIssue) {
        causes.add(
          ProbableCause(
            component: 'Courroie tambour & galet tendeur',
            confidencePercent: 82,
            severity: 'MEDIUM',
            explanation: isEn
                ? 'Drive belt tension drift or worn drum support rollers.'
                : 'Tension irrégulière de la courroie ou usure des paliers/galets de support tambour.',
          ),
        );
        checklist.add(
          MaintenanceActionItem(
            id: 'chk-2',
            priority: 'P2',
            component: 'Transmission tambour',
            action: isEn
                ? 'Verify drum belt alignment, inspect idler pulley bearing, and balance blower wheel.'
                : 'Vérifier l\'alignement de la courroie d\'entraînement, lubrifier/remplacer le galet tendeur et inspecter la turbine.',
            estimatedMinutes: 20,
          ),
        );
        parts.addAll(['Galet tendeur de tambour', 'Courroie d\'entraînement sèche-linge']);
      }
      checklist.add(
        MaintenanceActionItem(
          id: 'chk-3',
          priority: 'P2',
          component: 'Sondes humidité & Klixon',
          action: isEn
              ? 'Clean moisture sensor bars with isopropyl alcohol and test high-limit thermostat.'
              : 'Dégraisser les barres capteurs d\'humidité à l\'alcool isopropylique et tester le thermostat de sécurité.',
          estimatedMinutes: 10,
        ),
      );
    } else {
      if (hasTemp || hasEnergy || iotIssue) {
        causes.add(
          ProbableCause(
            component: 'Générateur vapeur & circuit déminéralisé',
            confidencePercent: 89,
            severity: 'HIGH',
            explanation: isEn
                ? 'Depleted demineralization resin or boiler scale reducing eco-steam efficiency.'
                : 'Saturation de la résine adoucissante ou entartrage léger de la chaudière altérant le rendement vapeur.',
          ),
        );
        checklist.add(
          MaintenanceActionItem(
            id: 'chk-1',
            priority: 'P1',
            component: 'Chaudière vapeur & adoucisseur',
            action: isEn
                ? 'Check water conductivity (< 20 µS/cm), replace resin cartridge, and descale boiler.'
                : 'Contrôler la conductivité de l\'eau (< 20 µS/cm), remplacer la cartouche résine et détartrer la chaudière.',
            estimatedMinutes: 30,
          ),
        );
        parts.addAll(['Cartouche résine déminéralisation', 'Kit joints Viton circuit vapeur']);
      }
      if (symptomTags.contains('dosing') || hasVib || iotIssue) {
        causes.add(
          ProbableCause(
            component: 'Pompes doseuses bio-solvants & buses',
            confidencePercent: 85,
            severity: 'MEDIUM',
            explanation: isEn
                ? 'Micro-nozzle scaling or peristaltic dosing membrane wear.'
                : 'Micro-obstruction des buses ou fatigue de membrane sur la pompe péristaltique de dosage écologique.',
          ),
        );
        checklist.add(
          MaintenanceActionItem(
            id: 'chk-2',
            priority: 'P2',
            component: 'Dosage & pulvérisation',
            action: isEn
                ? 'Calibrate dosing pumps, ultrasonic-clean spray nozzles, and inspect VOC carbon filter.'
                : 'Calibrer le débit des pompes doseuses, nettoyer les buses aux ultrasons et vérifier le filtre charbon actif.',
            estimatedMinutes: 20,
          ),
        );
        parts.addAll(['Buse micro-vapeur laiton', 'Filtre charbon actif COV']);
      }
    }

    if (causes.isEmpty) {
      causes.add(
        ProbableCause(
          component: profile.defaultComponents.first,
          confidencePercent: 94,
          severity: 'LOW',
          explanation: isEn
              ? 'No critical faults detected on this ${profile.canonicalType}. Normal operating wear.'
              : 'Aucun défaut critique détecté sur ce ${profile.canonicalType}. Usure normale conforme au cycle d\'exploitation.',
        ),
      );
    }

    if (checklist.isEmpty) {
      checklist.add(
        MaintenanceActionItem(
          id: 'chk-prev-1',
          priority: 'P3',
          component: profile.defaultComponents.first,
          action: isEn
              ? 'Perform standard preventive inspection (${profile.defaultComponents.join(' & ')}).'
              : 'Effectuer le contrôle préventif standard (${profile.defaultComponents.join(' & ')}).',
          estimatedMinutes: 15,
        ),
      );
    }

    checklist.add(
      MaintenanceActionItem(
        id: 'chk-iot-final',
        priority: 'P3',
        component: isEn ? 'IoT Gateway & Test Cycle' : 'Passerelle IoT & essai à vide',
        action: isEn
            ? 'Run a 5-min diagnostic test cycle, verify IoT telemetry sync, and clear maintenance alert.'
            : 'Lancer un cycle test court de 5 min, vérifier la remontée des capteurs IoT et réinitialiser l\'alerte maintenance.',
        estimatedMinutes: 10,
      ),
    );

    if (parts.isEmpty) {
      parts.addAll(
        isEn
            ? ['Preventive inspection kit', 'Silicone high-temp lubricant']
            : ['Kit contrôle préventif', 'Graisse silicone haute température'],
      );
    }

    final uniqueParts = parts.toSet().take(5).toList();
    final downtimeMinutes =
        checklist.fold<int>(0, (sum, item) => sum + item.estimatedMinutes);

    final String costStr;
    if (severity == 'NOMINAL') {
      costStr = '${(profile.minCostTnd * 0.5).round()} - ${profile.minCostTnd} TND';
    } else if (severity == 'SURVEILLANCE') {
      costStr =
          '${profile.minCostTnd} - ${((profile.minCostTnd + profile.maxCostTnd) / 2).round()} TND';
    } else {
      costStr =
          '${((profile.minCostTnd + profile.maxCostTnd) / 2).round()} - ${(profile.maxCostTnd * 1.25).round()} TND';
    }

    final String effRating;
    if (kwhPerKg <= profile.kwhPerKgWarn * 0.7) {
      effRating = 'A+';
    } else if (kwhPerKg <= profile.kwhPerKgWarn) {
      effRating = 'A';
    } else if (kwhPerKg <= profile.kwhPerKgCrit) {
      effRating = 'B';
    } else {
      effRating = 'C';
    }

    final societeName = societe?.nom ?? 'Atelier Partenaire ResiDry';
    String executiveSummary = isEn
        ? 'AI audit of "${machine.nom}" (${profile.canonicalType}, ${cap.toStringAsFixed(0)} kg) at $societeName reports an IoT health index of $sante% and a risk score of $riskScore/100 ($severity). Primary focus: ${causes.first.component} (${causes.first.confidencePercent}% confidence). Estimated service time: ~$downtimeMinutes min within $nextInspectionDays day(s).'
        : 'L\'audit IA de l\'équipement « ${machine.nom} » (${profile.canonicalType}, ${cap.toStringAsFixed(0)} kg) au sein de $societeName relève un indice de santé IoT de $sante% et un score de risque de $riskScore/100 ($severity). Axe prioritaire identifié : ${causes.first.component} (${causes.first.confidencePercent}% de confiance). Une intervention de ~$downtimeMinutes min est recommandée sous $nextInspectionDays jour(s).';

    var source = 'Moteur Diagnostic IA Embarqué (/api/ai/generate-maintenance-report)';

    if (useExternalAi) {
      final aiNarrative = await _tryExternalAiSummary(
        client: client,
        machine: machine,
        societeName: societeName,
        canonicalType: profile.canonicalType,
        severity: severity,
        symptoms: symptoms,
        notes: technicianNotes,
        isEn: isEn,
      );
      if (aiNarrative != null) {
        executiveSummary = aiNarrative;
        source = 'IA Cloud (Pollinations) + Moteur IoT ResiDry';
      }
    }

    final aiInsights = isEn
        ? '${profile.canonicalType} insight: ${severity == 'URGENT' || severity == 'CRITIQUE' ? 'Schedule downtime before peak locker turnover.' : 'Maintain Eco cycle rotation and monitor vibration trends.'}'
        : (technicianNotes.isEmpty
            ? 'Optimisation ${profile.canonicalType} : ${severity == 'URGENT' || severity == 'CRITIQUE' ? 'Planifier un arrêt technique avant le prochain pic de commandes casiers.' : 'Maintenir la rotation sur programmes Éco et surveiller la dérive vibratoire.'}'
            : 'Observation technicien intégrée (« $technicianNotes ») : diagnostic focalisé sur ${causes.take(2).map((c) => c.component).join(', ')}.');

    final preventiveAdvice = isEn
        ? 'Schedule preventive inspection every ${max(7, nextInspectionDays)} days to keep IoT health above 90%.'
        : 'Planifier un contrôle préventif tous les ${max(7, nextInspectionDays)} jours pour préserver le score IoT au-dessus de 90%.';

    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final reportId = 'RPT-$stamp-${machine.id}';

    final report = MaintenanceReport(
      reportId: reportId,
      generatedAt: now,
      endpoint: 'POST /api/ai/generate-maintenance-report',
      generationSource: source,
      language: language,
      reportType: reportType,
      societeId: societe?.id ?? machine.societeId,
      societeNom: societeName,
      societeAdresse: societe?.adresse ?? '',
      machineId: machine.id,
      machineNom: machine.nom,
      machineType: profile.canonicalType,
      machineStatut: machine.statut,
      machineCapaciteKg: cap,
      machineTemperatureC: machine.temperatureC,
      machineVibrationLevel: machine.vibrationLevel,
      machineConsommationKwh: machine.consommationKwh,
      machineSanteIot: sante,
      machineProgrammeActuel: machine.programmeActuel,
      symptoms: symptoms,
      technicianNotes: technicianNotes,
      healthScore: effectiveHealth,
      riskScore: riskScore,
      severity: severity,
      severityLabel: severityLabel,
      recommendedStatus: recommendedStatus,
      estimatedRemainingLifeHours: rulHours,
      nextInspectionDays: nextInspectionDays,
      estimatedDowntimeMinutes: downtimeMinutes,
      estimatedCostTnd: costStr,
      energyEfficiencyRating: effRating,
      energyKwhPerKg: kwhPerKg,
      executiveSummary: executiveSummary,
      aiInsights: aiInsights,
      sensorDiagnostics: diagnostics,
      probableCauses: causes,
      checklist: checklist,
      recommendedParts: uniqueParts,
      safetyPrecautions: isEn ? profile.safetyEn : profile.safetyFr,
      preventiveAdvice: preventiveAdvice,
      markdownReport: '',
    );

    return MaintenanceReport.fromJson({
      ...report.toJson(),
      'markdownReport': report.toFormattedShareText(),
    });
  }

  Future<String?> _tryExternalAiSummary({
    required http.Client client,
    required Machine machine,
    required String societeName,
    required String canonicalType,
    required String severity,
    required List<String> symptoms,
    required String notes,
    required bool isEn,
  }) async {
    try {
      final prompt =
          'Rédige un résumé exécutif technique de maintenance (2 à 3 phrases professionnelles maximum, en ${isEn ? 'anglais' : 'français'}) '
          'pour la machine "${machine.nom}" ($canonicalType, ${machine.capaciteKg.toStringAsFixed(0)} kg, '
          'statut: ${machine.statut}, santé IoT: ${machine.santeIot}%, temp: ${machine.temperatureC}°C, '
          'vibrations: ${machine.vibrationLevel} m/s², énergie: ${machine.consommationKwh} kWh) '
          'de la société "$societeName". Criticité: $severity.'
          '${symptoms.isNotEmpty ? ' Symptômes: ${symptoms.join(", ")}.' : ''}'
          '${notes.isNotEmpty ? ' Notes: $notes.' : ''}'
          ' Réponds uniquement par le texte technique sans guillemets ni puces.';

      final uri = Uri.parse(
        'https://text.pollinations.ai/${Uri.encodeComponent(prompt)}?model=openai&seed=${Random().nextInt(10000)}',
      );
      final response = await client.get(uri).timeout(const Duration(seconds: 3));
      if (response.statusCode == 200) {
        var result = response.body.trim();
        if (result.startsWith('"') && result.endsWith('"') && result.length > 2) {
          result = result.substring(1, result.length - 1);
        }
        if (result.length > 30 && !result.toLowerCase().contains('error')) {
          return result;
        }
      }
    } catch (_) {}
    return null;
  }

  static _MachineEngineeringProfile _resolveProfile(String type) {
    final normalized = type.trim().toLowerCase();
    if (normalized.contains('sèche') ||
        normalized.contains('seche') ||
        normalized.contains('dry')) {
      return const _MachineEngineeringProfile(
        canonicalType: 'Sèche-linge',
        tempIdleWarn: 36.0,
        tempCycleMax: 82.0,
        vibWarn: 1.2,
        vibCrit: 2.2,
        kwhPerKgWarn: 0.22,
        kwhPerKgCrit: 0.32,
        minCostTnd: 85,
        maxCostTnd: 220,
        defaultComponents: [
          'Filtre à peluches & condenseur',
          'Batterie chauffante & sonde CTN',
        ],
        safetyFr: [
          'Risque thermique : dépoussiérer les peluches autour de la résistance et du conduit.',
          'Couper l\'alimentation électrique et laisser refroidir la batterie 15 minutes.',
          'Contrôler le réarmement du thermostat Klixon avant remise en service.',
        ],
        safetyEn: [
          'Thermal & fire hazard: vacuum lint around heating coils and exhaust ducts.',
          'Disconnect mains power and allow heating assembly to cool for 15 minutes.',
          'Test safety thermal cutout before restarting production.',
        ],
      );
    }
    if (normalized.contains('éco') ||
        normalized.contains('eco') ||
        normalized.contains('vapeur') ||
        normalized.contains('pressing')) {
      return const _MachineEngineeringProfile(
        canonicalType: 'Nettoyage Écologique',
        tempIdleWarn: 35.0,
        tempCycleMax: 78.0,
        vibWarn: 1.0,
        vibCrit: 1.8,
        kwhPerKgWarn: 0.14,
        kwhPerKgCrit: 0.22,
        minCostTnd: 110,
        maxCostTnd: 280,
        defaultComponents: [
          'Générateur vapeur & adoucisseur',
          'Pompes doseuses bio-solvants',
        ],
        safetyFr: [
          'Dépressuriser complètement le générateur vapeur (0 bar) avant intervention.',
          'Porter gants nitrile et lunettes lors de la manipulation des bio-solvants.',
          'Vérifier l\'étanchéité du circuit vapeur sous pression au redémarrage.',
        ],
        safetyEn: [
          'Depressurize steam boiler completely (0 bar) before opening fittings.',
          'Wear nitrile gloves and protective goggles when handling bio-solvents.',
          'Perform a pressurized leak check prior to returning the unit to service.',
        ],
      );
    }
    return const _MachineEngineeringProfile(
      canonicalType: 'Lave-linge',
      tempIdleWarn: 40.0,
      tempCycleMax: 90.0,
      vibWarn: 1.5,
      vibCrit: 2.6,
      kwhPerKgWarn: 0.16,
      kwhPerKgCrit: 0.24,
      minCostTnd: 75,
      maxCostTnd: 190,
      defaultComponents: [
        'Roulements tambour & amortisseurs',
        'Résistance chauffante & pompe vidange',
      ],
      safetyFr: [
        'Consigner électriquement la machine et fermer l\'arrivée d\'eau avant ouverture.',
        'Vérifier la vidange complète de la cuve et le refroidissement sous 40°C.',
        'Effectuer un contrôle d\'isolement terre après intervention sur le circuit chauffant.',
      ],
      safetyEn: [
        'Isolate electrical supply and shut off water inlet before opening service panels.',
        'Verify full drum drainage and water temperature below 40°C.',
        'Perform earth-continuity checks after servicing heating components.',
      ],
    );
  }

  static Set<String> _extractSymptomTags(List<String> symptoms, String notes) {
    final corpus = '${symptoms.join(' ')} $notes'.toLowerCase();
    final tags = <String>{};
    if (RegExp(r'vibr|bruit|noise|claqu|tambour|drum|palier|roulement')
        .hasMatch(corpus)) {
      tags.add('vibration');
    }
    if (RegExp(r'chaud|surchauf|temp|heat|froid|cold|thermostat|vapeur')
        .hasMatch(corpus)) {
      tags.add('temperature');
    }
    if (RegExp(r'fuite|eau|water|leak|joint|hublot|door|porte')
        .hasMatch(corpus)) {
      tags.add('door');
    }
    if (RegExp(r'vidange|drain|pompe|bouch|evacu').hasMatch(corpus)) {
      tags.add('drain');
    }
    if (RegExp(r'peluche|lint|séchage|sechage|humid|air|condens|dry')
        .hasMatch(corpus)) {
      tags.add('airflow');
    }
    if (RegExp(r'kwh|énerg|energ|lent|slow|calcaire|power|long')
        .hasMatch(corpus)) {
      tags.add('energy');
    }
    if (RegExp(r'dos|solvant|buse|inject|odeur|smell|pression')
        .hasMatch(corpus)) {
      tags.add('dosing');
    }
    return tags;
  }
}
