import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ttttttteee/core/services/ai_company_description_service.dart';
import 'package:ttttttteee/features/laundry_companies/presentation/widgets/societe_form_dialog.dart';

void main() {
  group('AiCompanyDescriptionService', () {
    test('generates description based on provided company details', () async {
      final description = await AiCompanyDescriptionService.instance.generateDescription(
        nom: 'Pressing Étoile',
        adresse: 'Tunis Centre',
        capacite: '200',
        statut: 'Actif',
      );

      expect(description.isNotEmpty, isTrue);
      expect(description.contains('Pressing Étoile'), isTrue);
    });
  });

  group('SocieteFormDialog AI Button', () {
    testWidgets('shows warning snackbar if company name is empty when clicking AI button', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SocieteFormDialog(
                onSave: (_) {},
              ),
            ),
          ),
        ),
      );

      // Verify AI generation buttons are present
      expect(find.text('Générer avec l\'IA'), findsOneWidget);
      expect(find.byIcon(Icons.auto_awesome_rounded), findsNWidgets(2));

      // Click on AI generator without filling name
      await tester.tap(find.text('Générer avec l\'IA'));
      await tester.pump();

      expect(
        find.text('Veuillez d\'abord saisir le nom de la société.'),
        findsOneWidget,
      );
    });

    testWidgets('fills description field when company details are entered and AI is triggered', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SocieteFormDialog(
                onSave: (_) {},
              ),
            ),
          ),
        ),
      );

      // Enter company name and address
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nom de la Société *'),
        'WashExpress Tech',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Adresse complète *'),
        'Pôle Technologique Ghazela',
      );
      await tester.pump();

      // Trigger AI generation
      await tester.tap(find.text('Générer avec l\'IA'));
      await tester.pumpAndSettle();

      // Verify description text was populated
      final descriptionFieldFinder = find.widgetWithText(
        TextFormField,
        'Description de la société',
      );
      final TextFormField field = tester.widget<TextFormField>(
        descriptionFieldFinder,
      );
      expect(field.controller?.text.isNotEmpty, isTrue);
      expect(field.controller?.text.contains('WashExpress Tech'), isTrue);
    });
  });
}
