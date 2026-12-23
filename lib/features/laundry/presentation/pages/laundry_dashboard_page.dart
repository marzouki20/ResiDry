import 'dart:async';

import 'package:flutter/material.dart';

import '../../localization/laundry_locale.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/laundry_report.dart';
import '../../data/repositories/laundry_repository.dart';
import '../widgets/laundry_design.dart';
import '../widgets/laundry_language_button.dart';
import '../widgets/laundry_rating.dart';
import '../../domain/models/laundry_rating.dart';

/// Reads the repository again on entry/refresh: no sample figures or stale
/// totals passed by another role's screen.
class LaundryDashboardPage extends StatefulWidget {
  const LaundryDashboardPage({super.key, required this.repository});
  final LaundryRepository repository;
  @override
  State<LaundryDashboardPage> createState() => _LaundryDashboardPageState();
}

class _LaundryDashboardPageState extends State<LaundryDashboardPage> {
  late Future<LaundryReport> _report;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _report = widget.repository.getReport();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) _refresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _refresh() {
    final nextReport = widget.repository.getReport();
    setState(() {
      _report = nextReport;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.tr(fr: 'Tableau de bord', en: 'Dashboard', ar: 'لوحة المتابعة'),
      ),
      actions: [
        const LaundryLanguageButton(compact: true),
        IconButton(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
          tooltip: context.localize('Actualiser'),
        ),
      ],
    ),
    backgroundColor: AppColors.cream,
    body: FutureBuilder<LaundryReport>(
      future: _report,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: LaundryEmptyState(
              title: context.tr(
                fr: 'Statistiques indisponibles',
                en: 'Statistics unavailable',
                ar: 'الإحصائيات غير متاحة',
              ),
              action: FilledButton(
                onPressed: _refresh,
                child: Text(context.localize('Réessayer')),
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final report = snapshot.data!;
        final stats = report.statistics;
        final locale = MaterialLocalizations.of(context);
        final average = averageStars(report.ratings.values);
        final reviews = report.ratings.values.toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        final entries = <(String, String)>[
          if (average != null)
            (
              context.tr(
                fr: 'Note moyenne (avis : ${reviews.length})',
                en: 'Average rating (reviews: ${reviews.length})',
                ar: 'متوسط التقييم (الآراء: ${reviews.length})',
              ),
              '${average.toStringAsFixed(1)}/5',
            ),
          (
            context.tr(fr: 'Demandes', en: 'Requests', ar: 'الطلبات'),
            '${stats.totalRequests}',
          ),
          (
            context.tr(
              fr: 'À traiter / en traitement',
              en: 'Awaiting / in treatment',
              ar: 'بانتظار المعالجة / قيد المعالجة',
            ),
            '${stats.activeTreatmentRequests}',
          ),
          (
            context.tr(
              fr: 'Prêtes à livrer',
              en: 'Ready for delivery',
              ar: 'جاهزة للتسليم',
            ),
            '${stats.awaitingDeliveryRequests}',
          ),
          (context.localize('Livrées'), '${stats.deliveredRequests}'),
          (
            context.tr(
              fr: 'Traitement moyen',
              en: 'Average treatment time',
              ar: 'متوسط وقت المعالجة',
            ),
            stats.averageProcessingTime == null
                ? '—'
                : '${(stats.averageProcessingTime!.inSeconds / 60).toStringAsFixed(1)} min',
          ),
          (
            context.tr(
              fr: 'Retards de traitement',
              en: 'Treatment delays',
              ar: 'تأخر المعالجة',
            ),
            stats.activeTreatmentRequests > 0 &&
                    stats.missingDeadlineRequests ==
                        stats.activeTreatmentRequests
                ? '—'
                : '${stats.overdueTreatmentRequests}',
          ),
          if (stats.confirmedDeliveredValueMillimes != null)
            (
              context.tr(
                fr: 'Valeur livrée confirmée',
                en: 'Confirmed delivered value',
                ar: 'قيمة الطلبات المسلّمة المؤكدة',
              ),
              '${(stats.confirmedDeliveredValueMillimes! / 1000).toStringAsFixed(3)} DT',
            ),
          (
            context.tr(
              fr: 'Demandes à risque',
              en: 'Requests at risk',
              ar: 'طلبات معرّضة للتأخير',
            ),
            stats.activeTreatmentRequests > 0 &&
                    !report.priorities.any(
                      (priority) => priority.timing.isAtRisk != null,
                    )
                ? '—'
                : '${stats.atRiskTreatmentRequests}',
          ),
        ];
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            LaundrySectionHeader(
              accent: LaundryPalette.plum,
              title: context.tr(
                fr: 'Votre activité en chiffres',
                en: 'Your activity in figures',
                ar: 'نشاطك بالأرقام',
              ),
              subtitle:
                  '${locale.formatMediumDate(report.evaluatedAt.toLocal())} · ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(report.evaluatedAt.toLocal()))}',
              icon: Icons.insights_outlined,
            ),
            const SizedBox(height: 16),
            for (var row = 0; row < entries.length; row += 2)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _tile(row, entries[row])),
                      if (row + 1 < entries.length) ...[
                        const SizedBox(width: 12),
                        Expanded(child: _tile(row + 1, entries[row + 1])),
                      ],
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 18),
            Text(
              context.tr(
                fr: 'Durée moyenne : ${stats.measurableProcessingRequests} historique(s) complet(s) mesuré(s), ${stats.unmeasuredCompletedRequests} exclu(s). Du début du traitement au statut prêt.',
                en: 'Average: ${stats.measurableProcessingRequests} complete histories measured, ${stats.unmeasuredCompletedRequests} excluded. From treatment start to ready.',
                ar: 'المتوسط: ${stats.measurableProcessingRequests} سجلات مكتملة، واستبعاد ${stats.unmeasuredCompletedRequests}. من بدء المعالجة إلى الجاهزية.',
              ),
            ),
            if (stats.missingDeadlineRequests > 0) ...[
              const SizedBox(height: 12),
              Text(
                context.tr(
                  fr: '${stats.missingDeadlineRequests} demande(s) active(s) sans échéance : retard non évaluable.',
                  en: '${stats.missingDeadlineRequests} active request(s) have no deadline: delays cannot be assessed.',
                  ar: '${stats.missingDeadlineRequests} طلبات نشطة دون موعد نهائي: لا يمكن تقييم التأخير.',
                ),
              ),
            ],
            if (stats.confirmedDeliveredValueMillimes != null) ...[
              const SizedBox(height: 12),
              Text(
                context.tr(
                  fr: 'Valeur des prestations livrées, pas un encaissement. ${stats.unconfirmedDeliveredRequests} demande(s) livrée(s) sans tarif confirmé exclue(s).',
                  en: 'Value of delivered services, not collected payments. ${stats.unconfirmedDeliveredRequests} delivered request(s) without a confirmed price excluded.',
                  ar: 'قيمة الخدمات المسلّمة، وليست المدفوعات المقبوضة. استبعاد ${stats.unconfirmedDeliveredRequests} طلبات دون سعر مؤكد.',
                ),
              ),
            ],
            const SizedBox(height: 24),
            Text(
              context.tr(
                fr: 'Services les plus demandés',
                en: 'Most requested services',
                ar: 'الخدمات الأكثر طلبًا',
              ),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (stats.popularServices.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  context.tr(
                    fr: 'Aucune demande enregistrée.',
                    en: 'No saved requests.',
                    ar: 'لا توجد طلبات مسجلة.',
                  ),
                ),
              ),
            for (final service in stats.popularServices)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.localize(service.serviceCode)),
                trailing: Text('${service.requests}'),
              ),
            if (reviews.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text(
                context.tr(
                  fr: 'Derniers avis',
                  en: 'Latest reviews',
                  ar: 'أحدث الآراء',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final review in reviews.take(5))
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: LaundryRatingView(rating: review, showResident: true),
                ),
            ],
          ],
        );
      },
    ),
  );

  Widget _tile(int index, (String, String) entry) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const [
        LaundryPalette.mint,
        LaundryPalette.lilac,
        LaundryPalette.peach,
        LaundryPalette.sky,
      ][index % 4],
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            entry.$2,
            style: const TextStyle(
              fontSize: 26,
              color: AppColors.navy,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          entry.$1,
          style: const TextStyle(
            color: AppColors.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class LaundryDashboardButton extends StatelessWidget {
  const LaundryDashboardButton({super.key, required this.repository});
  final LaundryRepository repository;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => Navigator.of(context)
        .push(laundryRoute(() => LaundryDashboardPage(repository: repository))),
    icon: const Icon(Icons.insights_outlined),
    label: Text(
      context.tr(fr: 'Tableau de bord', en: 'Dashboard', ar: 'لوحة المتابعة'),
    ),
  );
}
