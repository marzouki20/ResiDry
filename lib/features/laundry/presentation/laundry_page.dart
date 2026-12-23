import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../data/repositories/laundry_repository.dart';
import '../domain/models/laundry_account.dart';
import '../domain/models/laundry_role.dart';
import '../localization/laundry_locale.dart';
import '../offline_demo/laundry_offline_demo.dart';
import 'pages/admin_laundry_page.dart';
import 'pages/laundry_workflow_page.dart';
import 'pages/resident_laundry_page.dart';
import 'widgets/laundry_design.dart';
import 'widgets/laundry_language_button.dart';
import 'widgets/laundry_messages.dart';

/// The single entrance to the Laundry feature. It reads the signed-in Firebase
/// account and opens the resident, company, driver or administrator space.
class LaundryPage extends StatefulWidget {
  const LaundryPage({super.key, this.showAppBar = true, this.repository});

  /// False when the host screen already provides its own app bar.
  final bool showAppBar;
  final LaundryRepository? repository;

  @override
  State<LaundryPage> createState() => _LaundryPageState();
}

class _LaundryPageState extends State<LaundryPage> {
  LaundryRepository? _repository;
  late Future<LaundryAccount> _account;

  @override
  void initState() {
    super.initState();
    if (widget.repository != null || Firebase.apps.isNotEmpty) {
      _repository = widget.repository ?? LaundryRepository();
      _account = _open();
      LaundryLanguageController.instance.addListener(_publish);
    }
  }

  @override
  void dispose() {
    LaundryLanguageController.instance.removeListener(_publish);
    super.dispose();
  }

  Future<LaundryAccount> _open() async {
    await LaundryLanguageController.instance.restore();
    final account = await _repository!.getCurrentUser();
    _publish();
    return account;
  }

  /// Emails follow the chosen language. Never blocks the screen.
  void _publish() => _repository!
      .publishProfile(LaundryLanguageController.instance.language)
      .ignore();

  @override
  Widget build(BuildContext context) {
    final repository = _repository;
    if (repository == null) {
      return LaundryOfflineDemo(showAppBar: widget.showAppBar);
    }
    return LaundryLocalized(
      child: FutureBuilder<LaundryAccount>(
        future: _account,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Scaffold(
              backgroundColor: AppColors.cream,
              body: Center(child: CircularProgressIndicator()),
            );
          }
          final account = snapshot.data;
          if (account == null) return _unavailable(context, snapshot.error);
          return switch (laundryRoleFromUserRole(account.role)!) {
            LaundryRole.admin => AdminLaundryPage(
              repository: repository,
              showAppBar: widget.showAppBar,
            ),
            LaundryRole.resident => ResidentLaundryPage(
              repository: repository,
              embedded: !widget.showAppBar,
            ),
            final role => _workflow(context, repository, role),
          };
        },
      ),
    );
  }

  Widget _workflow(
    BuildContext context,
    LaundryRepository repository,
    LaundryRole role,
  ) {
    final body = LaundryWorkflowView(repository: repository, role: role);
    if (!widget.showAppBar) return body;
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: AppBar(
        title: Text(
          context.localize(
            role == LaundryRole.driver
                ? 'Livraison du linge'
                : 'Gestion du pressing',
          ),
        ),
      ),
      body: body,
    );
  }

  Widget _unavailable(BuildContext context, Object? error) => Scaffold(
    backgroundColor: AppColors.cream,
    appBar: widget.showAppBar
        ? AppBar(actions: const [LaundryLanguageButton(compact: true)])
        : null,
    body: Center(
      child: SingleChildScrollView(
        child: LaundryEmptyState(
          icon: Icons.lock_outline_rounded,
          title: context.tr(
            fr: 'Espace linge indisponible',
            en: 'Laundry is unavailable',
            ar: 'مساحة الغسيل غير متاحة',
          ),
          description: error is LaundryException
              ? laundryMessage(context, error.message)
              : context.tr(
                  fr: 'Vérifiez votre connexion Internet et réessayez.',
                  en: 'Check your internet connection and try again.',
                  ar: 'تحقق من اتصالك بالإنترنت وأعد المحاولة.',
                ),
          action: FilledButton.icon(
            onPressed: () => setState(() => _account = _open()),
            icon: const Icon(Icons.refresh),
            label: Text(context.localize('Réessayer')),
          ),
        ),
      ),
    ),
  );
}
