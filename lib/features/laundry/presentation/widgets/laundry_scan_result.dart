import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/laundry_details.dart';
import '../../domain/models/laundry_item.dart';
import '../../localization/laundry_locale.dart';
import 'laundry_design.dart';

/// What the driver sees after scanning a resident's QR pass.
enum LaundryScanOutcome {
  /// The pass belongs to a ready request. Firebase has not checked it yet.
  found,

  /// Firebase accepted the code and saved the delivery.
  delivered,
  alreadyDelivered,
  notReady,
  unknown,
  notSaved,
}

/// Returns true when the main button is pressed: confirm, or scan again.
Future<bool> showLaundryScanResult(
  BuildContext context,
  LaundryScanOutcome outcome, {
  LaundryItem? item,
  LaundryDetails? details,
}) async =>
    await showLaundryDialog<bool>(
      context: context,
      builder: (_) =>
          LaundryScanResult(outcome: outcome, item: item, details: details),
    ) ??
    false;

class LaundryScanResult extends StatelessWidget {
  const LaundryScanResult({
    super.key,
    required this.outcome,
    this.item,
    this.details,
  });
  final LaundryScanOutcome outcome;
  final LaundryItem? item;
  final LaundryDetails? details;

  (Color, IconData) get _look => switch (outcome) {
    LaundryScanOutcome.found => (AppColors.navy, Icons.qr_code_2_rounded),
    LaundryScanOutcome.delivered => (LaundryPalette.teal, Icons.check_rounded),
    LaundryScanOutcome.alreadyDelivered => (
      const Color(0xFF126582),
      Icons.inventory_2_outlined,
    ),
    LaundryScanOutcome.notReady => (
      LaundryPalette.plum,
      Icons.hourglass_top_rounded,
    ),
    LaundryScanOutcome.unknown || LaundryScanOutcome.notSaved => (
      LaundryPalette.terracotta,
      Icons.priority_high_rounded,
    ),
  };

  (String, String) _texts(BuildContext context) => switch (outcome) {
    LaundryScanOutcome.found => (
      context.tr(
        fr: 'Pass trouvé',
        en: 'Pass found',
        ar: 'تم العثور على البطاقة',
      ),
      context.tr(
        fr: 'Remettez le linge, puis confirmez. Cette action termine la demande.',
        en: 'Hand over the laundry, then confirm. This completes the request.',
        ar: 'سلّم الغسيل ثم أكّد. هذا الإجراء ينهي الطلب.',
      ),
    ),
    LaundryScanOutcome.delivered => (
      context.tr(
        fr: 'Livraison confirmée',
        en: 'Delivery confirmed',
        ar: 'تم تأكيد التسليم',
      ),
      context.tr(
        fr: 'Le pass du résident a été vérifié.',
        en: 'The resident’s pass was verified.',
        ar: 'تم التحقق من بطاقة الساكن.',
      ),
    ),
    LaundryScanOutcome.alreadyDelivered => (
      context.tr(
        fr: 'Déjà livré',
        en: 'Already delivered',
        ar: 'تم التسليم سابقًا',
      ),
      context.tr(
        fr: 'Cette demande est terminée. Il n’y a rien à remettre.',
        en: 'This request is complete. There is nothing to hand over.',
        ar: 'هذا الطلب مكتمل. لا يوجد ما يُسلَّم.',
      ),
    ),
    LaundryScanOutcome.notReady => (
      context.tr(
        fr: 'Pas encore prêt',
        en: 'Not ready yet',
        ar: 'غير جاهز بعد',
      ),
      context.tr(
        fr: 'Le pressing n’a pas encore terminé cette demande.',
        en: 'The laundry company has not finished this request.',
        ar: 'لم تُنهِ المغسلة هذا الطلب بعد.',
      ),
    ),
    LaundryScanOutcome.unknown => (
      context.tr(
        fr: 'Pass non reconnu',
        en: 'Pass not recognised',
        ar: 'البطاقة غير معروفة',
      ),
      context.tr(
        fr: 'Aucune livraison prête ne correspond à ce QR code.',
        en: 'No ready delivery matches this QR code.',
        ar: 'لا يوجد تسليم جاهز يطابق رمز QR هذا.',
      ),
    ),
    LaundryScanOutcome.notSaved => (
      context.tr(
        fr: 'Livraison non enregistrée',
        en: 'Delivery not saved',
        ar: 'لم يُحفظ التسليم',
      ),
      context.tr(
        fr: 'Le pass a été refusé ou la connexion a échoué. Vérifiez la connexion et scannez à nouveau.',
        en: 'The pass was refused or the connection failed. Check the connection and scan again.',
        ar: 'رُفضت البطاقة أو انقطع الاتصال. تحقق من الاتصال وامسح مرة أخرى.',
      ),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (color, icon) = _look;
    final (title, subtitle) = _texts(context);
    final found = outcome == LaundryScanOutcome.found;
    final done = outcome == LaundryScanOutcome.delivered;
    final articles =
        details?.lines.fold<int>(0, (sum, line) => sum + line.quantity) ?? 0;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(24, 30, 24, 26),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                    colors: [color, Color.lerp(color, Colors.black, .22)!],
                  ),
                ),
                child: Column(
                  children: [
                    _Badge(icon: icon, color: color),
                    const SizedBox(height: 18),
                    Semantics(
                      header: true,
                      liveRegion: true,
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, height: 1.4),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (item != null) ...[
                      _row(
                        context.tr(
                          fr: 'Résident',
                          en: 'Resident',
                          ar: 'الساكن',
                        ),
                        item!.residentName,
                      ),
                      _row(
                        context.tr(fr: 'Demande', en: 'Request', ar: 'الطلب'),
                        '#${item!.id}',
                        ltr: true,
                      ),
                      _row(
                        context.tr(fr: 'Service', en: 'Service', ar: 'الخدمة'),
                        laundryServiceText(context, item!.serviceType),
                      ),
                      if (articles > 0)
                        _row(
                          context.tr(
                            fr: 'Articles',
                            en: 'Items',
                            ar: 'عدد القطع',
                          ),
                          '$articles',
                        ),
                      if (outcome == LaundryScanOutcome.notReady)
                        _row(
                          context.tr(fr: 'Statut', en: 'Status', ar: 'الحالة'),
                          laundryStatusText(context, item!.status),
                        ),
                      const SizedBox(height: 10),
                    ],
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: color),
                      onPressed: () => Navigator.pop(context, !done),
                      child: Text(
                        found
                            ? context.localize('Confirmer la livraison')
                            : done
                            ? context.tr(fr: 'Terminé', en: 'Done', ar: 'تم')
                            : context.tr(
                                fr: 'Scanner à nouveau',
                                en: 'Scan again',
                                ar: 'المسح مرة أخرى',
                              ),
                      ),
                    ),
                    if (!done)
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(
                          found
                              ? context.localize('Annuler')
                              : context.tr(
                                  fr: 'Fermer',
                                  en: 'Close',
                                  ar: 'إغلاق',
                                ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value, {bool ltr = false}) => Container(
    padding: const EdgeInsets.symmetric(vertical: 11),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AppColors.line)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: AppColors.muted)),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: Text(
            value,
            textAlign: TextAlign.end,
            textDirection: ltr ? TextDirection.ltr : null,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: .6, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 420),
    curve: Curves.easeOutBack,
    builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
    child: Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .22),
        shape: BoxShape.circle,
      ),
      child: Container(
        width: 72,
        height: 72,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 42, color: color),
      ),
    ),
  );
}
