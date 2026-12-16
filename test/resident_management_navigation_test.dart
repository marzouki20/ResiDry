import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ttttttteee/features/residents/presentation/pages/resident_management_page.dart';

void main() {
  testWidgets('resident management exposes all four admin sections', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ResidentManagementPage())),
    );
    await tester.pump();

    expect(find.text('Résidents'), findsOneWidget);
    expect(find.text('Résidences'), findsOneWidget);
    expect(find.text('Appartements'), findsOneWidget);
    expect(find.text("Demandes d'association"), findsOneWidget);

    await tester.tap(find.text('Appartements'));
    await tester.pump();
    expect(find.text('Apartments'), findsOneWidget);

    await tester.ensureVisible(find.text("Demandes d'association"));
    await tester.tap(find.text("Demandes d'association"));
    await tester.pump();
    expect(find.byType(TabBarView), findsOneWidget);
  });
}
