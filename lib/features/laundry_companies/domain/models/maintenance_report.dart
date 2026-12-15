import 'dart:convert';

class SensorDiagnostic {
  final String sensor;
  final String value;
  final String nominalRange;
  final String status; // 'OK', 'WARN', 'CRITICAL'
  final String analysis;

  const SensorDiagnostic({
    required this.sensor,
    required this.value,
    required this.nominalRange,
    required this.status,
    required this.analysis,
  });

  Map<String, Object?> toJson() => {
        'sensor': sensor,
        'value': value,
        'nominalRange': nominalRange,
        'status': status,
        'analysis': analysis,
      };

  factory SensorDiagnostic.fromJson(Map<String, dynamic> json) {
    return SensorDiagnostic(
      sensor: json['sensor'] as String? ?? '',
      value: json['value'] as String? ?? '',
      nominalRange: json['nominalRange'] as String? ?? '',
      status: json['status'] as String? ?? 'OK',
      analysis: json['analysis'] as String? ?? '',
    );
  }
}

class ProbableCause {
  final String component;
  final int confidencePercent;
  final String severity; // 'LOW', 'MEDIUM', 'HIGH'
  final String explanation;

  const ProbableCause({
    required this.component,
    required this.confidencePercent,
    required this.severity,
    required this.explanation,
  });

  Map<String, Object?> toJson() => {
        'component': component,
        'confidencePercent': confidencePercent,
        'severity': severity,
        'explanation': explanation,
      };

  factory ProbableCause.fromJson(Map<String, dynamic> json) {
    return ProbableCause(
      component: json['component'] as String? ?? '',
      confidencePercent: (json['confidencePercent'] as num?)?.toInt() ?? 75,
      severity: json['severity'] as String? ?? 'MEDIUM',
      explanation: json['explanation'] as String? ?? '',
    );
  }
}

class MaintenanceActionItem {
  final String id;
  final String priority; // 'P1', 'P2', 'P3'
  final String component;
  final String action;
  final int estimatedMinutes;
  final bool done;

  const MaintenanceActionItem({
    required this.id,
    required this.priority,
    required this.component,
    required this.action,
    required this.estimatedMinutes,
    this.done = false,
  });

  MaintenanceActionItem copyWith({bool? done}) {
    return MaintenanceActionItem(
      id: id,
      priority: priority,
      component: component,
      action: action,
      estimatedMinutes: estimatedMinutes,
      done: done ?? this.done,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'priority': priority,
        'component': component,
        'action': action,
        'estimatedMinutes': estimatedMinutes,
        'done': done,
      };

  factory MaintenanceActionItem.fromJson(Map<String, dynamic> json) {
    return MaintenanceActionItem(
      id: json['id'] as String? ?? '',
      priority: json['priority'] as String? ?? 'P2',
      component: json['component'] as String? ?? '',
      action: json['action'] as String? ?? '',
      estimatedMinutes: (json['estimatedMinutes'] as num?)?.toInt() ?? 15,
      done: json['done'] as bool? ?? false,
    );
  }
}

class MaintenanceReport {
  final String reportId;
  final DateTime generatedAt;
  final String endpoint;
  final String generationSource;
  final String language;
  final String reportType;

  final String societeId;
  final String societeNom;
  final String societeAdresse;

  final String machineId;
  final String machineNom;
  final String machineType;
  final String machineStatut;
  final double machineCapaciteKg;
  final double machineTemperatureC;
  final double machineVibrationLevel;
  final double machineConsommationKwh;
  final int machineSanteIot;
  final String? machineProgrammeActuel;

  final List<String> symptoms;
  final String technicianNotes;

  final int healthScore;
  final int riskScore;
  final String severity; // 'NOMINAL', 'SURVEILLANCE', 'URGENT', 'CRITIQUE'
  final String severityLabel;
  final String recommendedStatus;
  final int estimatedRemainingLifeHours;
  final int nextInspectionDays;
  final int estimatedDowntimeMinutes;
  final String estimatedCostTnd;
  final String energyEfficiencyRating;
  final double energyKwhPerKg;

  final String executiveSummary;
  final String aiInsights;
  final List<SensorDiagnostic> sensorDiagnostics;
  final List<ProbableCause> probableCauses;
  final List<MaintenanceActionItem> checklist;
  final List<String> recommendedParts;
  final List<String> safetyPrecautions;
  final String preventiveAdvice;
  final String markdownReport;

  const MaintenanceReport({
    required this.reportId,
    required this.generatedAt,
    required this.endpoint,
    required this.generationSource,
    required this.language,
    required this.reportType,
    required this.societeId,
    required this.societeNom,
    required this.societeAdresse,
    required this.machineId,
    required this.machineNom,
    required this.machineType,
    required this.machineStatut,
    required this.machineCapaciteKg,
    required this.machineTemperatureC,
    required this.machineVibrationLevel,
    required this.machineConsommationKwh,
    required this.machineSanteIot,
    this.machineProgrammeActuel,
    required this.symptoms,
    required this.technicianNotes,
    required this.healthScore,
    required this.riskScore,
    required this.severity,
    required this.severityLabel,
    required this.recommendedStatus,
    required this.estimatedRemainingLifeHours,
    required this.nextInspectionDays,
    required this.estimatedDowntimeMinutes,
    required this.estimatedCostTnd,
    required this.energyEfficiencyRating,
    required this.energyKwhPerKg,
    required this.executiveSummary,
    required this.aiInsights,
    required this.sensorDiagnostics,
    required this.probableCauses,
    required this.checklist,
    required this.recommendedParts,
    required this.safetyPrecautions,
    required this.preventiveAdvice,
    required this.markdownReport,
  });

  int get completedStepsCount => checklist.where((item) => item.done).length;
  int get totalStepsCount => checklist.length;
  double get checklistProgress =>
      checklist.isEmpty ? 0.0 : completedStepsCount / checklist.length;

  MaintenanceReport copyWith({
    List<MaintenanceActionItem>? checklist,
    String? machineStatut,
  }) {
    return MaintenanceReport(
      reportId: reportId,
      generatedAt: generatedAt,
      endpoint: endpoint,
      generationSource: generationSource,
      language: language,
      reportType: reportType,
      societeId: societeId,
      societeNom: societeNom,
      societeAdresse: societeAdresse,
      machineId: machineId,
      machineNom: machineNom,
      machineType: machineType,
      machineStatut: machineStatut ?? this.machineStatut,
      machineCapaciteKg: machineCapaciteKg,
      machineTemperatureC: machineTemperatureC,
      machineVibrationLevel: machineVibrationLevel,
      machineConsommationKwh: machineConsommationKwh,
      machineSanteIot: machineSanteIot,
      machineProgrammeActuel: machineProgrammeActuel,
      symptoms: symptoms,
      technicianNotes: technicianNotes,
      healthScore: healthScore,
      riskScore: riskScore,
      severity: severity,
      severityLabel: severityLabel,
      recommendedStatus: recommendedStatus,
      estimatedRemainingLifeHours: estimatedRemainingLifeHours,
      nextInspectionDays: nextInspectionDays,
      estimatedDowntimeMinutes: estimatedDowntimeMinutes,
      estimatedCostTnd: estimatedCostTnd,
      energyEfficiencyRating: energyEfficiencyRating,
      energyKwhPerKg: energyKwhPerKg,
      executiveSummary: executiveSummary,
      aiInsights: aiInsights,
      sensorDiagnostics: sensorDiagnostics,
      probableCauses: probableCauses,
      checklist: checklist ?? this.checklist,
      recommendedParts: recommendedParts,
      safetyPrecautions: safetyPrecautions,
      preventiveAdvice: preventiveAdvice,
      markdownReport: markdownReport,
    );
  }

  Map<String, Object?> toJson() => {
        'reportId': reportId,
        'generatedAt': generatedAt.toIso8601String(),
        'endpoint': endpoint,
        'generationSource': generationSource,
        'language': language,
        'reportType': reportType,
        'societe': {
          'id': societeId,
          'nom': societeNom,
          'adresse': societeAdresse,
        },
        'machine': {
          'id': machineId,
          'societeId': societeId,
          'nom': machineNom,
          'type': machineType,
          'statut': machineStatut,
          'capaciteKg': machineCapaciteKg,
          'temperatureC': machineTemperatureC,
          'vibrationLevel': machineVibrationLevel,
          'consommationKwh': machineConsommationKwh,
          'santeIot': machineSanteIot,
          'programmeActuel': machineProgrammeActuel,
        },
        'symptoms': symptoms,
        'technicianNotes': technicianNotes,
        'healthScore': healthScore,
        'riskScore': riskScore,
        'severity': severity,
        'severityLabel': severityLabel,
        'recommendedStatus': recommendedStatus,
        'estimatedRemainingLifeHours': estimatedRemainingLifeHours,
        'nextInspectionDays': nextInspectionDays,
        'estimatedDowntimeMinutes': estimatedDowntimeMinutes,
        'estimatedCostTnd': estimatedCostTnd,
        'energyEfficiencyRating': energyEfficiencyRating,
        'energyKwhPerKg': energyKwhPerKg,
        'executiveSummary': executiveSummary,
        'aiInsights': aiInsights,
        'sensorDiagnostics': sensorDiagnostics.map((s) => s.toJson()).toList(),
        'probableCauses': probableCauses.map((c) => c.toJson()).toList(),
        'checklist': checklist.map((i) => i.toJson()).toList(),
        'recommendedParts': recommendedParts,
        'safetyPrecautions': safetyPrecautions,
        'preventiveAdvice': preventiveAdvice,
        'markdownReport': markdownReport,
      };

  factory MaintenanceReport.fromJson(Map<String, dynamic> json) {
    final soc = (json['societe'] as Map<String, dynamic>?) ?? const {};
    final mach = (json['machine'] as Map<String, dynamic>?) ?? const {};
    return MaintenanceReport(
      reportId: json['reportId'] as String? ?? 'RPT-UNKNOWN',
      generatedAt: DateTime.tryParse(json['generatedAt'] as String? ?? '') ??
          DateTime.now(),
      endpoint:
          json['endpoint'] as String? ?? 'POST /api/ai/generate-maintenance-report',
      generationSource: json['generationSource'] as String? ?? 'ResiDry AI',
      language: json['language'] as String? ?? 'fr',
      reportType: json['reportType'] as String? ?? 'Diagnostic complet',
      societeId: soc['id'] as String? ?? mach['societeId'] as String? ?? '',
      societeNom: soc['nom'] as String? ?? 'Atelier ResiDry',
      societeAdresse: soc['adresse'] as String? ?? '',
      machineId: mach['id'] as String? ?? '',
      machineNom: mach['nom'] as String? ?? 'Machine',
      machineType: mach['type'] as String? ?? 'Lave-linge',
      machineStatut: mach['statut'] as String? ?? 'Disponible',
      machineCapaciteKg: (mach['capaciteKg'] as num?)?.toDouble() ?? 15.0,
      machineTemperatureC: (mach['temperatureC'] as num?)?.toDouble() ?? 25.0,
      machineVibrationLevel: (mach['vibrationLevel'] as num?)?.toDouble() ?? 0.5,
      machineConsommationKwh:
          (mach['consommationKwh'] as num?)?.toDouble() ?? 1.0,
      machineSanteIot: (mach['santeIot'] as num?)?.toInt() ?? 95,
      machineProgrammeActuel: mach['programmeActuel'] as String?,
      symptoms: ((json['symptoms'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      technicianNotes: json['technicianNotes'] as String? ?? '',
      healthScore: (json['healthScore'] as num?)?.toInt() ?? 90,
      riskScore: (json['riskScore'] as num?)?.toInt() ?? 10,
      severity: json['severity'] as String? ?? 'NOMINAL',
      severityLabel: json['severityLabel'] as String? ?? 'Opérationnel',
      recommendedStatus: json['recommendedStatus'] as String? ?? 'Disponible',
      estimatedRemainingLifeHours:
          (json['estimatedRemainingLifeHours'] as num?)?.toInt() ?? 240,
      nextInspectionDays: (json['nextInspectionDays'] as num?)?.toInt() ?? 15,
      estimatedDowntimeMinutes:
          (json['estimatedDowntimeMinutes'] as num?)?.toInt() ?? 30,
      estimatedCostTnd: json['estimatedCostTnd'] as String? ?? '60 - 120 TND',
      energyEfficiencyRating:
          json['energyEfficiencyRating'] as String? ?? 'A',
      energyKwhPerKg: (json['energyKwhPerKg'] as num?)?.toDouble() ?? 0.1,
      executiveSummary: json['executiveSummary'] as String? ?? '',
      aiInsights: json['aiInsights'] as String? ?? '',
      sensorDiagnostics:
          ((json['sensorDiagnostics'] as List<dynamic>?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(SensorDiagnostic.fromJson)
              .toList(),
      probableCauses: ((json['probableCauses'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ProbableCause.fromJson)
          .toList(),
      checklist: ((json['checklist'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MaintenanceActionItem.fromJson)
          .toList(),
      recommendedParts:
          ((json['recommendedParts'] as List<dynamic>?) ?? const [])
              .map((e) => e.toString())
              .toList(),
      safetyPrecautions:
          ((json['safetyPrecautions'] as List<dynamic>?) ?? const [])
              .map((e) => e.toString())
              .toList(),
      preventiveAdvice: json['preventiveAdvice'] as String? ?? '',
      markdownReport: json['markdownReport'] as String? ?? '',
    );
  }

  Map<String, Object?> toDbMap() => {
        'reportId': reportId,
        'machineId': machineId,
        'societeId': societeId,
        'machineName': machineNom,
        'machineType': machineType,
        'severity': severity,
        'healthScore': healthScore,
        'riskScore': riskScore,
        'generatedAt': generatedAt.toIso8601String(),
        'reportJson': jsonEncode(toJson()),
      };

  factory MaintenanceReport.fromDbMap(Map<String, Object?> map) {
    final raw = map['reportJson'] as String? ?? '{}';
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return MaintenanceReport.fromJson(decoded);
  }

  String toFormattedShareText() {
    final buffer = StringBuffer();
    buffer.writeln('🔧 *RAPPORT DE MAINTENANCE IA — RESIDRY*');
    buffer.writeln('Réf: $reportId | Type: $reportType');
    buffer.writeln('Atelier: $societeNom');
    buffer.writeln(
      'Machine: *$machineNom* ($machineType · ${machineCapaciteKg.toStringAsFixed(0)} kg)',
    );
    buffer.writeln(
      'Criticité: *$severity* ($severityLabel) · Santé IoT: $machineSanteIot% · Risque: $riskScore/100',
    );
    buffer.writeln('');
    buffer.writeln('📋 *Synthèse IA :*');
    buffer.writeln(executiveSummary);
    buffer.writeln('');
    buffer.writeln('📊 *Capteurs IoT :*');
    for (final s in sensorDiagnostics) {
      buffer.writeln('• ${s.sensor}: ${s.value} [${s.status}]');
    }
    buffer.writeln('');
    buffer.writeln('🛠️ *Checklist Technicien ($completedStepsCount/$totalStepsCount) :*');
    for (final item in checklist) {
      final mark = item.done ? '✅' : '⬜';
      buffer.writeln(
        '$mark [${item.priority}] ${item.action} (~${item.estimatedMinutes} min)',
      );
    }
    buffer.writeln('');
    buffer.writeln(
      '⏱️ Durée estimée: $estimatedDowntimeMinutes min | 💰 Coût estimé: $estimatedCostTnd',
    );
    return buffer.toString();
  }
}
