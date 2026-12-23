import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../localization/laundry_locale.dart';
import '../../domain/models/laundry_item.dart';
import '../../domain/models/laundry_role.dart';
import '../../data/repositories/laundry_repository.dart';
import '../widgets/laundry_digital_pass_sheet.dart';
import '../widgets/laundry_request_editor.dart';
import 'laundry_tariffs_page.dart';
import 'laundry_dashboard_page.dart';
import 'laundry_sorting_page.dart';
import 'laundry_complaints_page.dart';
import '../widgets/laundry_async_state.dart';
import '../widgets/laundry_history_dialog.dart';
import '../widgets/laundry_insights.dart';
import '../widgets/laundry_design.dart';
import '../widgets/laundry_rating.dart';
import '../widgets/laundry_timing.dart';

class AdminLaundryPage extends StatefulWidget {
  const AdminLaundryPage({
    super.key,
    required this.repository,
    this.showAppBar = true,
  });

  final LaundryRepository repository;
  final bool showAppBar;

  @override
  State<AdminLaundryPage> createState() => _AdminLaundryPageState();
}

class _AdminLaundryPageState extends State<AdminLaundryPage>
    with LaundryAsyncState<AdminLaundryPage> {
  LaundryRepository get _repository => widget.repository;
  @override
  LaundryRepository get liveRepository => _repository;

  LaundryStatus? _selectedStatus;
  bool _onlyUnpriced = false;
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final filteredItems = items
        .where(
          (item) =>
              (_selectedStatus == null || item.status == _selectedStatus) &&
              (!_onlyUnpriced || !item.priceConfirmed) &&
              matchesLaundrySearch(item, _search),
        )
        .toList();
    final confirmedTotal = items
        .where((item) => item.priceConfirmed)
        .fold<double>(0, (total, item) => total + item.price);

    final body = requestBody(
      CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LaundrySectionHeader(
                    accent: LaundryPalette.plum,
                    title: context.tr(
                      fr: 'Gestion du linge',
                      en: 'Laundry management',
                      ar: 'إدارة الغسيل',
                    ),
                    subtitle: context.tr(
                      fr: 'Toutes les demandes, un suivi clair.',
                      en: 'Every request, clearly tracked.',
                      ar: 'جميع الطلبات مع متابعة واضحة.',
                    ),
                    icon: Icons.local_laundry_service_outlined,
                    action: widget.showAppBar
                        ? null
                        : FilledButton.icon(
                            onPressed: _showAddDialog,
                            icon: const Icon(Icons.add_rounded),
                            label: Text(context.localize('Ajouter')),
                          ),
                  ),
                  Wrap(
                    children: [
                      LaundryDashboardButton(repository: _repository),
                      LaundryComplaintsButton(repository: _repository),
                      LaundrySortingButton(
                        repository: _repository,
                        onReturn: reload,
                      ),
                      TextButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          laundryRoute(
                            () => LaundryTariffsPage(repository: _repository),
                          ),
                        ),
                        icon: const Icon(Icons.price_change_outlined),
                        label: Text(
                          context.tr(
                            fr: 'Tarifs',
                            en: 'Tariffs',
                            ar: '\u0627\u0644\u062a\u0639\u0631\u064a\u0641\u0627\u062a',
                          ),
                        ),
                      ),
                    ],
                  ),
                  LaundryOverview(items: items, role: LaundryRole.admin),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: AppColors.line),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      context.tr(
                        fr: 'Total des tarifs validés : ${confirmedTotal.toStringAsFixed(3)} DT',
                        en: 'Confirmed prices total: ${confirmedTotal.toStringAsFixed(3)} DT',
                        ar: 'إجمالي الأسعار المؤكدة: ${confirmedTotal.toStringAsFixed(3)} DT',
                      ),
                      style: const TextStyle(
                        color: AppColors.navy,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  LaundrySearchField(
                    onChanged: (value) => setState(() => _search = value),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(child: _buildFilters()),
          if (filteredItems.isEmpty)
            SliverToBoxAdapter(
              child: LaundryEmptyState(
                title: context.localize('Aucun élément trouvé'),
                description: context.tr(
                  fr: 'Ajoutez une demande ou ajustez vos filtres.',
                  en: 'Add a request or adjust your filters.',
                  ar: 'أضف طلبًا أو عدّل المرشحات.',
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
              sliver: SliverList.builder(
                itemCount: filteredItems.length,
                itemBuilder: (context, index) =>
                    _buildLaundryCard(filteredItems[index]),
              ),
            ),
        ],
      ),
    );
    if (!widget.showAppBar) return body;
    return Scaffold(
      appBar: AppBar(title: Text(context.localize('Gestion du linge'))),
      body: body,
      floatingActionButton: loadError != null
          ? null
          : FloatingActionButton.extended(
              heroTag: 'laundry-create',
              onPressed: busy || loading || loadError != null
                  ? null
                  : _showAddDialog,
              backgroundColor: AppColors.navy,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: Text(context.localize('Ajouter')),
            ),
    );
  }

  // ------------------------------------------------------------
  // FILTRES
  // ------------------------------------------------------------

  Widget _buildFilters() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: FilterChip(
              label: Text(
                context.tr(
                  fr: 'Tarifs à valider',
                  en: 'Prices to confirm',
                  ar: 'أسعار بانتظار التأكيد',
                ),
              ),
              selected: _onlyUnpriced,
              onSelected: (value) => setState(() => _onlyUnpriced = value),
            ),
          ),
          _buildFilterChip(label: 'Toutes', status: null),
          _buildFilterChip(label: 'Déposé', status: LaundryStatus.deposited),
          _buildFilterChip(
            label: 'En traitement',
            status: LaundryStatus.processing,
          ),
          _buildFilterChip(label: 'Prêt', status: LaundryStatus.ready),
          _buildFilterChip(label: 'Livré', status: LaundryStatus.delivered),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required LaundryStatus? status,
  }) {
    final isSelected = _selectedStatus == status;

    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(context.localize(label)),
        selected: isSelected,
        onSelected: (_) {
          setState(() {
            _selectedStatus = status;
          });
        },
        selectedColor: AppColors.cyan.withValues(alpha: 0.18),
        labelStyle: TextStyle(
          color: isSelected ? AppColors.navy : AppColors.muted,
          fontWeight: FontWeight.w600,
        ),
        side: BorderSide(color: isSelected ? AppColors.cyan : AppColors.line),
      ),
    );
  }

  // ------------------------------------------------------------
  // LAUNDRY CARD
  // ------------------------------------------------------------

  Widget _buildLaundryCard(LaundryItem item) => LaundryRequestCard(
    item: item,
    showPrice: true,
    paymentState: report?.details[item.id]?.paymentState,
    badges: laundryBadges(context, report?.details[item.id]),
    footer: report?.ratings[item.id] == null
        ? null
        : LaundryRatingView(rating: report!.ratings[item.id]!),
    warning: laundryHasTimingWarning(report, item.id),
    notice: item.residentId == null
        ? context.localize('Aucun compte résident associé.')
        : laundryTimingText(context, report, item.id),
    actions: [
      if (item.status == LaundryStatus.deposited &&
          (report?.details[item.id]?.rewardRequested ?? false) &&
          !(report?.details[item.id]?.rewardUsed ?? false))
        FilledButton.icon(
          onPressed: () => perform(() => _repository.applyReward(item.id)),
          icon: const Icon(Icons.card_giftcard_rounded),
          label: Text(
            context.tr(
              fr: 'Accorder le lavage offert',
              en: 'Grant free wash',
              ar: 'منح الغسيل المجاني',
            ),
          ),
        ),
      if (!item.priceConfirmed)
        FilledButton.tonalIcon(
          onPressed: () => perform(() => _repository.confirmPrice(item.id)),
          icon: const Icon(Icons.price_check_rounded),
          label: Text(
            context.tr(
              fr: 'Valider le tarif',
              en: 'Confirm price',
              ar: 'تأكيد السعر',
            ),
          ),
        ),
      TextButton.icon(
        onPressed: () => showLaundryHistory(context, _repository, item),
        icon: const Icon(Icons.history),
        label: Text(context.localize('Détails')),
      ),
      TextButton.icon(
        onPressed: () {
          final labels = {
            'washing': context.localize('Lavage'),
            'ironing': context.localize('Repassage'),
            'dry_cleaning': context.localize('Nettoyage à sec'),
          };
          showLaundryDigitalPass(
            context,
            _repository
                .getDetails(item.id)
                .then(
                  (d) => LaundryPassData.fromDetails(
                    d,
                    showPrice: true,
                    serviceLabels: labels,
                  ),
                ),
          );
        },
        icon: const Icon(Icons.confirmation_number_outlined),
        label: Text(context.tr(fr: 'Pass', en: 'Pass', ar: 'البطاقة')),
      ),
      TextButton.icon(
        onPressed: () => _showEditDialog(item),
        icon: const Icon(Icons.edit_outlined),
        label: Text(context.localize('Modifier')),
      ),
      TextButton.icon(
        onPressed: () => _deleteItem(item),
        icon: const Icon(Icons.delete_outline),
        label: Text(context.localize('Supprimer')),
        style: TextButton.styleFrom(foregroundColor: const Color(0xFFB44242)),
      ),
    ],
  );

  @override
  Future<List<LaundryItem>> fetchItems() async {
    final account = await _repository.getCurrentUser();
    if (laundryRoleFromUserRole(account.role) != LaundryRole.admin) {
      throw const LaundryException(
        'Cet espace est réservé aux administrateurs.',
      );
    }
    report = await _repository.getReport();
    return report!.workloads.map((w) => w.item).toList();
  }

  void _showAddDialog() => _openAdminForm();
  void _showEditDialog(LaundryItem item) => _openAdminForm(item);

  Future<void> _openAdminForm([LaundryItem? item]) async {
    final saved = await showLaundryDialog<bool>(
      context: context,
      builder: (_) => LaundryRequestEditor(repository: _repository, item: item),
    );
    if (saved == true && mounted) await reload();
  }

  Future<void> _deleteItem(LaundryItem item) async {
    final confirmed = await showLaundryDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.localize('Supprimer la commande')),
        content: Text('#${item.id} · ${item.residentName}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.localize('Annuler')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.localize('Supprimer')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await perform(() async {
      await _repository.deleteRequest(item.id);
    });
  }
}
