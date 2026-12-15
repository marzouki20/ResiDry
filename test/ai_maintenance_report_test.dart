import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite/sqflite.dart';
import 'package:ttttttteee/core/services/ai_maintenance_report_service.dart';
import 'package:ttttttteee/database/database.dart';
import 'package:ttttttteee/features/laundry_companies/data/sample_laundry_data.dart';
import 'package:ttttttteee/features/laundry_companies/domain/models/machine.dart';
import 'package:ttttttteee/features/laundry_companies/domain/models/maintenance_report.dart';
import 'package:ttttttteee/features/laundry_companies/presentation/company_interface.dart';
import 'package:ttttttteee/features/laundry_companies/presentation/pages/machine_detail_page.dart';
import 'package:ttttttteee/features/laundry_companies/presentation/pages/maintenance_report_page.dart';

void main() {
  setUpAll(() async {
    await AppDatabase.instance.configurePathForTesting(inMemoryDatabasePath);
  });

  group('AiMaintenanceReportService', () {
    test(
      'posts to /api/ai/generate-maintenance-report and parses backend JSON response',
      () async {
        late Uri capturedUri;
        late Map<String, dynamic> capturedPayload;

        final mockClient = MockClient((request) async {
          capturedUri = request.url;
          capturedPayload = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'reportId': 'RPT-API-001',
              'generatedAt': '2026-12-02T14:00:00Z',
              'endpoint': 'POST /api/ai/generate-maintenance-report',
              'generationSource': 'API POST /api/ai/generate-maintenance-report',
              'language': 'fr',
              'reportType': 'Diagnostic complet',
              'societe': {
                'id': 'SOC-002',
                'nom': 'Clean&Dry Residence Service',
                'adresse': 'Ariana',
              },
              'machine': {
                'id': 'MCH-202',
                'societeId': 'SOC-002',
                'nom': 'SmartDryer 300',
                'type': 'Sèche-linge',
                'statut': 'Maintenance',
                'capaciteKg': 15.0,
                'temperatureC': 19.0,
                'vibrationLevel': 0.5,
                'consommationKwh': 3.5,
                'santeIot': 68,
              },
              'symptoms': ['Séchage trop long'],
              'technicianNotes': 'Test API',
              'healthScore': 64,
              'riskScore': 74,
              'severity': 'URGENT',
              'severityLabel': 'Maintenance Prioritaire Requise',
              'recommendedStatus': 'Maintenance',
              'estimatedRemainingLifeHours': 120,
              'nextInspectionDays': 2,
              'estimatedDowntimeMinutes': 45,
              'estimatedCostTnd': '140 - 220 TND',
              'energyEfficiencyRating': 'B',
              'energyKwhPerKg': 0.23,
              'executiveSummary': 'Synthèse générée par API REST.',
              'aiInsights': 'Nettoyer le condenseur en priorité.',
              'sensorDiagnostics': [
                {
                  'sensor': 'Santé IoT',
                  'value': '68%',
                  'nominalRange': '88 - 100%',
                  'status': 'CRITICAL',
                  'analysis': 'Indice IoT critique.',
                }
              ],
              'probableCauses': [
                {
                  'component': 'Condenseur & circuit d\'extraction d\'air',
                  'confidencePercent': 92,
                  'severity': 'HIGH',
                  'explanation': 'Obstruction détectée.',
                }
              ],
              'checklist': [
                {
                  'id': 'chk-1',
                  'priority': 'P1',
                  'component': 'Condenseur',
                  'action': 'Nettoyer le filtre et le condenseur.',
                  'estimatedMinutes': 25,
                  'done': false,
                }
              ],
              'recommendedParts': ['Filtre condenseur'],
              'safetyPrecautions': ['Couper alimentation.'],
              'preventiveAdvice': 'Contrôle hebdomadaire.',
              'markdownReport': '# Rapport',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final machine = Machine(
          id: 'MCH-202',
          societeId: 'SOC-002',
          nom: 'SmartDryer 300',
          type: 'Sèche-linge',
          statut: 'Maintenance',
          capaciteKg: 15.0,
          temperatureC: 19.0,
          vibrationLevel: 0.5,
          consommationKwh: 3.5,
          santeIot: 68,
        );

        final report =
            await AiMaintenanceReportService.instance.generateMaintenanceReport(
          machine: machine,
          societe: initialSocietesLavage[1],
          symptoms: const ['Séchage trop long'],
          technicianNotes: 'Test API',
          useExternalAi: false,
          persist: false,
          httpClient: mockClient,
        );

        expect(capturedUri.path, '/api/ai/generate-maintenance-report');
        expect((capturedPayload['machine'] as Map)['nom'], 'SmartDryer 300');
        expect(report.reportId, 'RPT-API-001');
        expect(report.severity, 'URGENT');
        expect(report.executiveSummary, 'Synthèse générée par API REST.');
        expect(report.probableCauses.first.confidencePercent, 92);
      },
    );

    test(
      'generates tailored offline diagnostics per machine type when backend is offline',
      () async {
        final offlineClient = MockClient(
          (_) async => http.Response('Service Unavailable', 503),
        );

        final washer = Machine(
          id: 'MCH-W1',
          societeId: 'SOC-001',
          nom: 'WashPro 900',
          type: 'Lave-linge',
          statut: 'En cycle',
          capaciteKg: 20.0,
          temperatureC: 60.0,
          vibrationLevel: 2.9,
          consommationKwh: 3.8,
          santeIot: 74,
        );
        final eco = Machine(
          id: 'MCH-E1',
          societeId: 'SOC-001',
          nom: 'EcoSteam X',
          type: 'Nettoyage Écologique',
          statut: 'Disponible',
          capaciteKg: 20.0,
          temperatureC: 24.0,
          vibrationLevel: 0.3,
          consommationKwh: 0.4,
          santeIot: 99,
        );

        final washerReport =
            await AiMaintenanceReportService.instance.generateMaintenanceReport(
          machine: washer,
          useExternalAi: false,
          persist: false,
          httpClient: offlineClient,
        );
        final ecoReport =
            await AiMaintenanceReportService.instance.generateMaintenanceReport(
          machine: eco,
          useExternalAi: false,
          persist: false,
          httpClient: offlineClient,
        );

        expect(
          washerReport.probableCauses
              .any((c) => c.component.contains('Roulements')),
          isTrue,
        );
        expect(washerReport.severity, anyOf('URGENT', 'CRITIQUE'));
        expect(ecoReport.severity, 'NOMINAL');
        expect(ecoReport.energyEfficiencyRating, 'A+');
      },
    );

    test('persists and retrieves maintenance reports in SQLite', () async {
      final db = AppDatabase.instance;
      final report = MaintenanceReport(
        reportId: 'RPT-SQLITE-TEST-1',
        generatedAt: DateTime(2026, 12, 2, 12, 0),
        endpoint: 'POST /api/ai/generate-maintenance-report',
        generationSource: 'Test Suite',
        language: 'fr',
        reportType: 'Diagnostic complet',
        societeId: 'SOC-001',
        societeNom: 'EcoWash Express Premium',
        societeAdresse: 'Tunis',
        machineId: 'MCH-SQLITE-1',
        machineNom: 'EcoDrum Test',
        machineType: 'Lave-linge',
        machineStatut: 'Disponible',
        machineCapaciteKg: 15.0,
        machineTemperatureC: 24.0,
        machineVibrationLevel: 0.3,
        machineConsommationKwh: 0.5,
        machineSanteIot: 98,
        symptoms: const [],
        technicianNotes: '',
        healthScore: 98,
        riskScore: 10,
        severity: 'NOMINAL',
        severityLabel: 'Équipement Opérationnel',
        recommendedStatus: 'Disponible',
        estimatedRemainingLifeHours: 600,
        nextInspectionDays: 30,
        estimatedDowntimeMinutes: 20,
        estimatedCostTnd: '40 - 75 TND',
        energyEfficiencyRating: 'A+',
        energyKwhPerKg: 0.03,
        executiveSummary: 'RAS',
        aiInsights: 'Maintenir Éco 30°C.',
        sensorDiagnostics: const [],
        probableCauses: const [],
        checklist: const [
          MaintenanceActionItem(
            id: 'step-1',
            priority: 'P3',
            component: 'Passerelle IoT',
            action: 'Vérifier synchronisation',
            estimatedMinutes: 10,
          ),
        ],
        recommendedParts: const ['Kit préventif'],
        safetyPrecautions: const ['Consigner machine'],
        preventiveAdvice: 'Contrôle mensuel',
        markdownReport: '# OK',
      );

      await db.saveMaintenanceReport(report);
      final fetched =
          await db.getMaintenanceReportsForMachine('MCH-SQLITE-1');
      expect(fetched.any((r) => r.reportId == 'RPT-SQLITE-TEST-1'), isTrue);

      await db.deleteMaintenanceReport('RPT-SQLITE-TEST-1');
      final afterDelete =
          await db.getMaintenanceReportsForMachine('MCH-SQLITE-1');
      expect(
        afterDelete.any((r) => r.reportId == 'RPT-SQLITE-TEST-1'),
        isFalse,
      );
    });
  });

  group('AI Maintenance Report UI flow', () {
    setUp(() {
      AiMaintenanceReportService.instance.skipDatabaseForTesting = true;
    });

    tearDown(() {
      AiMaintenanceReportService.instance.skipDatabaseForTesting = false;
    });

    testWidgets(
      'generates a machine-tailored AI report from MachineDetailPage on compact viewport',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final dryer = initialSocietesLavage[1].machines.last; // SmartDryer 300
        var updatedMachine = dryer;

        await tester.pumpWidget(
          MaterialApp(
            home: MachineDetailPage(
              machine: dryer,
              societe: initialSocietesLavage[1],
              onMachineUpdated: (m) => updatedMachine = m,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final generateBtn = find.text('Générer Rapport de Maintenance IA');
        await tester.ensureVisible(generateBtn);
        expect(generateBtn, findsOneWidget);
        await tester.tap(generateBtn);
        await tester.pumpAndSettle();

        expect(find.text('Rapport Maintenance IA'), findsOneWidget);
        expect(
          find.text('POST /api/ai/generate-maintenance-report'),
          findsOneWidget,
        );
        expect(find.text('Séchage trop long'), findsOneWidget);

        await tester.tap(find.text('Séchage trop long'));
        await tester.pump();

        final submitBtn = find.text('Générer le Rapport de Maintenance IA');
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(find.byType(MaintenanceReportPage), findsOneWidget);
        expect(find.text('Synthèse Exécutive IA'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Matrice Capteurs & Télémétrie IoT'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.text('Matrice Capteurs & Télémétrie IoT'),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Causes Probables (Diagnostic IA)'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.text('Causes Probables (Diagnostic IA)'),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Plan d’Intervention Technicien'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.text('Plan d’Intervention Technicien'),
          findsOneWidget,
        );

        // Toggle first checklist checkbox and verify completion counter updates.
        await tester.tap(find.byType(CheckboxListTile).first);
        await tester.pumpAndSettle();
        expect(find.textContaining('1/'), findsOneWidget);

        expect(updatedMachine.id, dryer.id);
      },
    );

    testWidgets(
      'SocieteInterface displays AI Rapport button without overflow on compact viewport',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const MaterialApp(
            home: SocieteInterface(userName: 'EcoWash Express Premium'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Rapport IA'), findsWidgets);
      },
    );
  });
}
