import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/services/laundry_api.dart';
import '../../localization/laundry_locale.dart';
import 'laundry_design.dart';

Future<void> showLaundryPayment(
  BuildContext context,
  LaundryApi api,
  String laundryId,
) => showLaundryDialog<void>(
  context: context,
  builder: (_) => LaundryPaymentDialog(api: api, laundryId: laundryId),
);

/// Shows the exact test charge before opening Stripe's own secure page.
class LaundryPaymentDialog extends StatefulWidget {
  const LaundryPaymentDialog({
    super.key,
    required this.api,
    required this.laundryId,
    this.openUrl,
  });
  final LaundryApi api;
  final String laundryId;
  final Future<bool> Function(Uri url)? openUrl;

  @override
  State<LaundryPaymentDialog> createState() => _LaundryPaymentDialogState();
}

class _LaundryPaymentDialogState extends State<LaundryPaymentDialog> {
  LaundryPaymentQuote? _quote;
  String? _error;
  bool _busy = true, _opened = false, _paid = false;

  @override
  void initState() {
    super.initState();
    _run(() async => _quote = await widget.api.quote(widget.laundryId));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (mounted) {
      setState(() {
        _busy = true;
        _error = null;
      });
    }
    String? error;
    try {
      await action();
    } on LaundryApiException catch (failure) {
      // Paid from another device, or confirmed by Stripe in the meantime.
      if (failure.code == 'already_paid') {
        _paid = true;
      } else {
        error = failure.code;
      }
    } catch (_) {
      error = 'server_error';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Future<void> _pay() => _run(() async {
    final url = await widget.api.checkout(widget.laundryId);
    final open =
        widget.openUrl ??
        (Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);
    if (!await open(url)) throw const LaundryApiException('browser');
    _opened = true;
  });

  Future<void> _check() => _run(() async {
    _paid = await widget.api.refreshPayment(widget.laundryId) == 'paid';
    if (!_paid) throw const LaundryApiException('not_paid_yet');
  });

  String _errorText(BuildContext context) => switch (_error) {
    'not_paid_yet' => context.tr(
      fr: 'Stripe n’a pas encore confirmé ce paiement.',
      en: 'Stripe has not confirmed this payment yet.',
      ar: 'لم تؤكد Stripe هذا الدفع بعد.',
    ),
    'not_configured' || 'stripe_not_configured' => context.tr(
      fr: 'Le paiement n’est pas encore configuré sur le serveur.',
      en: 'Payment is not configured on the server yet.',
      ar: 'لم يتم إعداد الدفع على الخادم بعد.',
    ),
    'connection_failed' => context.tr(
      fr: 'Serveur injoignable. Vérifiez votre connexion.',
      en: 'Server unreachable. Check your connection.',
      ar: 'تعذر الوصول إلى الخادم. تحقق من اتصالك.',
    ),
    _ => context.tr(
      fr: 'Paiement impossible pour le moment. Réessayez.',
      en: 'Payment is not possible right now. Try again.',
      ar: 'الدفع غير ممكن حاليًا. أعد المحاولة.',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final quote = _quote;
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      icon: Icon(
        _paid ? Icons.verified_rounded : Icons.credit_card_rounded,
        color: _paid ? LaundryPalette.teal : AppColors.navy,
        size: 34,
      ),
      title: Text(
        _paid
            ? context.tr(
                fr: 'Paiement confirmé',
                en: 'Payment confirmed',
                ar: 'تم تأكيد الدفع',
              )
            : context.tr(
                fr: 'Payer cette demande',
                en: 'Pay for this request',
                ar: 'دفع هذا الطلب',
              ),
        textAlign: TextAlign.center,
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (quote != null) ...[
                Text(
                  '${(quote.totalMillimes / 1000).toStringAsFixed(3)} DT',
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr(
                    fr: 'Débit de test Stripe : ${_charge(quote)}. Aucun argent réel n’est prélevé.',
                    en: 'Stripe test charge: ${_charge(quote)}. No real money is taken.',
                    ar: 'مبلغ Stripe التجريبي: ${_charge(quote)}. لن يتم خصم أي مال حقيقي.',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.muted, height: 1.5),
                ),
              ],
              if (_busy)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator(),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    _errorText(context),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.localize('Fermer')),
        ),
        if (!_paid && _opened)
          TextButton(
            onPressed: _busy ? null : _check,
            child: Text(
              context.tr(fr: 'J’ai payé', en: 'I have paid', ar: 'لقد دفعت'),
            ),
          ),
        if (!_paid)
          FilledButton(
            onPressed: _busy || quote == null || !quote.available ? null : _pay,
            child: Text(
              context.tr(
                fr: 'Continuer vers Stripe',
                en: 'Continue to Stripe',
                ar: 'المتابعة إلى Stripe',
              ),
            ),
          ),
      ],
    );
  }

  String _charge(LaundryPaymentQuote quote) =>
      '${(quote.chargeMinor / 100).toStringAsFixed(2)} ${quote.chargeCurrency.toUpperCase()}';
}
