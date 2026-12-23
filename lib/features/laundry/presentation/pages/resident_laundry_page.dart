import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../localization/laundry_locale.dart';
import '../../domain/models/laundry_item.dart';
import '../../domain/models/laundry_role.dart';
import '../../domain/models/laundry_account.dart';
import '../../data/repositories/laundry_repository.dart';
import '../../domain/services/loyalty_service.dart';
import '../widgets/laundry_async_state.dart';
import '../widgets/laundry_digital_pass_sheet.dart';
import '../widgets/laundry_history_dialog.dart';
import '../widgets/laundry_insights.dart';
import '../widgets/laundry_design.dart';
import 'laundry_dashboard_page.dart';
import 'laundry_complaints_page.dart';
import '../widgets/laundry_request_editor.dart';
import '../widgets/laundry_timing.dart';
import '../widgets/laundry_loyalty_card.dart';
import '../widgets/laundry_payment.dart';
import '../widgets/laundry_rating.dart';
import '../widgets/laundry_preferences.dart';

// Laundry requests belonging to one resident.
class ResidentLaundryPage extends StatefulWidget {
  const ResidentLaundryPage({
    super.key,
    required this.repository,
    this.embedded = false,
  });

  final LaundryRepository repository;
  final bool embedded;

  @override
  State<ResidentLaundryPage> createState() => _ResidentLaundryPageState();
}

class _ResidentLaundryPageState extends State<ResidentLaundryPage>
    with LaundryAsyncState<ResidentLaundryPage> {
  bool _showDelivered = false;
  LaundryAccount? _account;

  String get _residentName => _account?.name ?? '';
  LaundryRepository get _repository => widget.repository;
  LaundryLoyalty get _loyalty =>
      const LoyaltyService().summarize(report?.details.values ?? const []);
  @override
  LaundryRepository get liveRepository => _repository;

  @override
  Widget build(BuildContext context) {
    final body = requestBody(
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          LaundrySectionHeader(
            title: context.tr(
              fr: 'Bienvenue, $_residentName',
              en: 'Welcome, $_residentName',
              ar: 'مرحبًا، $_residentName',
            ),
            subtitle: context.tr(
              fr: 'Confiez votre linge, suivez chaque étape.',
              en: 'Send your laundry and follow every step.',
              ar: 'أرسل غسيلك وتابع كل مرحلة.',
            ),
            icon: Icons.local_laundry_service_outlined,
            action: FilledButton.icon(
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add_rounded),
              label: Text(context.localize('Nouvelle demande')),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              LaundryDashboardButton(repository: _repository),
              LaundryComplaintsButton(repository: _repository),
              LaundryPreferencesButton(repository: _repository),
            ],
          ),
          LaundryLoyaltyCard(loyalty: _loyalty),
          LaundryOverview(items: items, role: LaundryRole.resident),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(context.localize('En cours')),
                selected: !_showDelivered,
                onSelected: (_) => setState(() => _showDelivered = false),
              ),
              ChoiceChip(
                label: Text(context.localize('Livrées')),
                selected: _showDelivered,
                onSelected: (_) => setState(() => _showDelivered = true),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (items.isEmpty)
            LaundryEmptyState(
              title: context.localize('Vous n’avez aucune demande de linge.'),
              description: context.tr(
                fr: 'Votre première demande commence ici.',
                en: 'Your first request starts here.',
                ar: 'ابدأ طلبك الأول هنا.',
              ),
            ),
          if (items.isNotEmpty &&
              !items.any(
                (item) =>
                    (item.status == LaundryStatus.delivered) == _showDelivered,
              ))
            LaundryEmptyState(
              title: context.localize('Aucune demande dans cette catégorie.'),
            ),
          for (final item in items.where(
            (item) =>
                (item.status == LaundryStatus.delivered) == _showDelivered,
          ))
            _buildItemCard(item),
        ],
      ),
    );
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: AppBar(
        title: Text(context.localize('Mes demandes de linge')),
        backgroundColor: AppColors.cream,
      ),
      body: body,
    );
  }

  // Display one laundry request.
  Widget _buildItemCard(LaundryItem item) {
    final canModify = item.status == LaundryStatus.deposited;
    final details = report?.details[item.id];
    final rating = report?.ratings[item.id];
    return LaundryRequestCard(
      item: item,
      showResident: false,
      showProgress: true,
      paymentState: details?.paymentState,
      badges: laundryBadges(context, details),
      footer: rating == null ? null : LaundryRatingView(rating: rating),
      warning: laundryHasTimingWarning(report, item.id),
      notice: _notice([
        if (!canModify)
          context.localize(
            'Cette demande a été prise en charge et ne peut plus être modifiée.',
          ),
        if (laundryTimingText(context, report, item.id) != null)
          laundryTimingText(context, report, item.id)!,
      ]),
      actions: [
        if (item.status == LaundryStatus.delivered && rating == null)
          FilledButton.tonalIcon(
            onPressed: () => _rate(item),
            icon: const Icon(Icons.star_outline_rounded),
            label: Text(context.tr(fr: 'Évaluer', en: 'Rate', ar: 'تقييم')),
          ),
        if (canModify &&
            details != null &&
            !details.rewardRequested &&
            !details.rewardUsed &&
            details.paymentState == null &&
            _loyalty.available > 0)
          FilledButton.tonalIcon(
            onPressed: () => perform(() => _repository.requestReward(item.id)),
            icon: const Icon(Icons.card_giftcard_rounded),
            label: Text(
              context.tr(
                fr: 'Utiliser un lavage offert',
                en: 'Use a free wash',
                ar: 'استخدام غسيل مجاني',
              ),
            ),
          ),
        if (_repository.api.enabled &&
            item.priceConfirmed &&
            !(details?.rewardUsed ?? false) &&
            details?.paymentState != 'paid')
          FilledButton.tonalIcon(
            onPressed: () async {
              await showLaundryPayment(context, _repository.api, item.id);
              if (mounted) await reload(quiet: true);
            },
            icon: const Icon(Icons.credit_card_rounded),
            label: Text(context.tr(fr: 'Payer', en: 'Pay', ar: 'الدفع')),
          ),
        TextButton.icon(
          onPressed: () => Navigator.of(context).push(
            laundryRoute(
              () => LaundryComplaintsPage(
                repository: _repository,
                laundryId: item.id,
              ),
            ),
          ),
          icon: const Icon(Icons.report_problem_outlined),
          label: Text(
            context.tr(fr: 'Réclamer', en: 'Report an issue', ar: 'تقديم شكوى'),
          ),
        ),
        TextButton.icon(
          onPressed: () => showLaundryHistory(context, _repository, item),
          icon: const Icon(Icons.history),
          label: Text(context.localize('Historique')),
        ),
        TextButton.icon(
          onPressed: () {
            final labels = {
              'washing': context.localize('Lavage'),
              'ironing': context.localize('Repassage'),
              'dry_cleaning': context.localize('Nettoyage à sec'),
            };
            showLaundryDigitalPass(context, _pass(item, labels));
          },
          icon: const Icon(Icons.confirmation_number_outlined),
          label: Text(context.tr(fr: 'Pass', en: 'Pass', ar: 'البطاقة')),
        ),
        if (canModify) ...[
          TextButton.icon(
            onPressed: () => _openForm(item: item),
            icon: const Icon(Icons.edit_outlined),
            label: Text(context.localize('Modifier')),
          ),
          TextButton.icon(
            onPressed: () => _confirmDelete(item),
            icon: const Icon(Icons.delete_outline),
            label: Text(context.localize('Supprimer')),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFB44242),
            ),
          ),
        ],
      ],
    );
  }

  /// The pass still opens without its QR code when the code is unavailable.
  Future<LaundryPassData> _pass(
    LaundryItem item,
    Map<String, String> labels,
  ) async {
    final details = await _repository.getDetails(item.id);
    String? qrText;
    if (details.item.status != LaundryStatus.delivered) {
      try {
        qrText = (await _repository.getPassCode(item.id)).text;
      } catch (_) {}
    }
    return LaundryPassData.fromDetails(
      details,
      showPrice: false,
      qrText: qrText,
      serviceLabels: labels,
    );
  }

  Future<void> _rate(LaundryItem item) async {
    final saved = await showLaundryDialog<bool>(
      context: context,
      builder: (_) =>
          LaundryRatingDialog(repository: _repository, laundryId: item.id),
    );
    if (saved == true && mounted) await reload(quiet: true);
  }

  String? _notice(List<String> parts) =>
      parts.isEmpty ? null : parts.join('\n');

  Future<void> _openForm({LaundryItem? item}) async {
    final saved = await showLaundryDialog<bool>(
      context: context,
      builder: (_) => LaundryRequestEditor(repository: _repository, item: item),
    );
    if (saved == true && mounted) await reload();
  }

  @override
  Future<List<LaundryItem>> fetchItems() async {
    final account = await _repository.getCurrentUser();
    if (laundryRoleFromUserRole(account.role) != LaundryRole.resident) {
      throw const LaundryException('Cet espace est réservé aux résidents.');
    }
    _account = account;
    report = await _repository.getReport();
    return report!.workloads.map((w) => w.item).toList();
  }

  @override
  void didUpdateWidget(covariant ResidentLaundryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      items = [];
      _account = null;
      reload();
    }
  }

  // Ask for confirmation before deleting.
  Future<void> _confirmDelete(LaundryItem item) async {
    final confirmed = await showLaundryDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(context.localize('Supprimer la demande ?')),
          content: Text('#${item.id}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.localize('Annuler')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE45858),
              ),
              child: Text(context.localize('Supprimer')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    await perform(() async {
      await _repository.deleteRequest(item.id);
    });
  }
}
