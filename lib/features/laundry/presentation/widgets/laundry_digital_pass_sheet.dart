import 'package:flutter/material.dart';

import '../../localization/laundry_locale.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/models/laundry_item.dart';
import '../../data/models/laundry_details.dart';
import 'laundry_care_labels.dart';
import 'laundry_design.dart';
import 'laundry_qr_code.dart';

class LaundryPassLineView {
  const LaundryPassLineView({
    required this.garment,
    required this.serviceLabel,
    required this.quantity,
    this.weightGrams,
    this.instructions = '',
    this.careFinish,
    this.fragrance,
    this.careProgram,
    this.lockerCode,
    this.priceLabel,
  });

  final String garment;
  final String serviceLabel;
  final int quantity;
  final int? weightGrams;
  final String instructions;
  final String? careFinish;
  final String? fragrance;
  final String? careProgram;
  final String? lockerCode;
  final String? priceLabel;
}

class LaundryPassData {
  const LaundryPassData({
    required this.id,
    required this.residentName,
    required this.status,
    required this.createdAt,
    required this.lines,
    this.totalLabel,
    this.paymentLabel,
    this.qrText,
  });

  final String id;
  final String residentName;
  final LaundryStatus status;
  final DateTime createdAt;
  final List<LaundryPassLineView> lines;
  final String? totalLabel;
  final String? paymentLabel;

  /// Present only on the resident's own phone, until delivery.
  final String? qrText;

  factory LaundryPassData.fromDetails(
    LaundryDetails details, {
    required bool showPrice,
    String? qrText,
    Map<String, String> serviceLabels = const {},
  }) {
    String serviceName(String id) =>
        serviceLabels[id] ??
        switch (id) {
          'washing' => 'Lavage',
          'ironing' => 'Repassage',
          'dry_cleaning' => 'Nettoyage à sec',
          _ => id,
        };
    return LaundryPassData(
      id: details.item.id,
      residentName: details.item.residentName,
      status: details.item.status,
      createdAt: details.item.createdAt,
      qrText: qrText,
      totalLabel: showPrice && details.item.priceConfirmed
          ? '${details.item.price.toStringAsFixed(3)} DT'
          : null,
      lines: [
        if (details.lines.isEmpty)
          LaundryPassLineView(
            garment: details.item.serviceType,
            serviceLabel: details.item.serviceType,
            quantity: 1,
          )
        else
          for (final line in details.lines)
            LaundryPassLineView(
              garment: line.garment,
              serviceLabel: serviceName(line.serviceId),
              quantity: line.quantity,
              weightGrams: line.weightGrams,
              instructions: line.instructions,
              careFinish: line.careFinish,
              fragrance: line.fragrance,
              careProgram: line.careProgram,
              lockerCode: line.lockerCode,
              priceLabel: showPrice && line.totalMillimes != null
                  ? '${(line.totalMillimes! / 1000).toStringAsFixed(3)} DT'
                  : null,
            ),
      ],
    );
  }
}

Future<void> showLaundryDigitalPass(
  BuildContext context,
  Future<LaundryPassData> passFuture,
) {
  return showLaundryDialog<void>(
    context: context,
    builder: (_) => LaundryDigitalPassDialog(passFuture: passFuture),
  );
}

class LaundryDigitalPassDialog extends StatelessWidget {
  const LaundryDigitalPassDialog({super.key, required this.passFuture});

  final Future<LaundryPassData> passFuture;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 540,
          maxHeight: MediaQuery.sizeOf(context).height * .88,
        ),
        child: FutureBuilder<LaundryPassData>(
          future: passFuture,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      context.tr(
                        fr: 'Impossible d’ouvrir le pass linge.',
                        en: 'Unable to open the laundry pass.',
                        ar: 'تعذر فتح بطاقة الغسيل.',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(context.localize('Fermer')),
                    ),
                  ],
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.all(40),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [CircularProgressIndicator()],
                ),
              );
            }
            final pass = snapshot.data!;
            final date = laundryDay(pass.createdAt);
            final lockers = pass.lines
                .map((l) => l.lockerCode)
                .whereType<String>()
                .where((c) => c.isNotEmpty)
                .toSet()
                .toList();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(22),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                      colors: [AppColors.navy, Color(0xFF1F4B7A)],
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'RESIDRY',
                              style: TextStyle(
                                color: Color(0xFFE7C888),
                                fontSize: 11,
                                letterSpacing: 2.0,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              context.tr(
                                fr: 'Pass linge',
                                en: 'Laundry pass',
                                ar: 'بطاقة العناية بالملابس',
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${pass.residentName} · $date',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: .82),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.local_laundry_service_rounded,
                          color: AppColors.navy,
                          size: 40,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            LaundryStatusPill(status: pass.status),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.cream,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.line),
                              ),
                              child: SelectableText(
                                '#${pass.id}',
                                style: const TextStyle(
                                  color: AppColors.navy,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            for (final locker in lockers)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: LaundryPalette.sky,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  context.tr(
                                    fr: 'Casier $locker',
                                    en: 'Locker $locker',
                                    ar: 'خزانة $locker',
                                  ),
                                  style: const TextStyle(
                                    color: AppColors.navy,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        LaundryProgress(status: pass.status),
                        const SizedBox(height: 18),
                        if (pass.qrText != null) ...[
                          Center(child: LaundryQrCode(text: pass.qrText!)),
                          const SizedBox(height: 10),
                          Center(
                            child: Text(
                              context.tr(
                                fr: 'Montrez ce code au livreur uniquement quand vous recevez votre linge.',
                                en: 'Show this code to the driver only when you receive your laundry.',
                                ar: 'أظهر هذا الرمز للسائق فقط عند استلام غسيلك.',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppColors.muted),
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                        if (pass.totalLabel != null ||
                            pass.paymentLabel != null)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 16),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: LaundryPalette.mint,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                if (pass.totalLabel != null)
                                  Text(
                                    pass.totalLabel!,
                                    style: const TextStyle(
                                      color: LaundryPalette.teal,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                if (pass.paymentLabel != null)
                                  Text(
                                    pass.paymentLabel!,
                                    style: const TextStyle(
                                      color: AppColors.navy,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        Text(
                          context.tr(
                            fr: 'Détail des pièces & soins',
                            en: 'Garments and care',
                            ar: 'تفاصيل الملابس والعناية',
                          ),
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (final line in pass.lines)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.cream,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${line.quantity} × ${line.garment}',
                                        style: const TextStyle(
                                          color: AppColors.navy,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    if (line.priceLabel != null)
                                      Text(
                                        line.priceLabel!,
                                        style: const TextStyle(
                                          color: LaundryPalette.teal,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    line.serviceLabel,
                                    if (line.weightGrams != null)
                                      '${(line.weightGrams! / 1000).toStringAsFixed(3)} kg',
                                  ].join(' · '),
                                  style: const TextStyle(
                                    color: AppColors.muted,
                                    fontSize: 12,
                                  ),
                                ),
                                LaundryCareBadges(
                                  careFinish: line.careFinish,
                                  fragrance: line.fragrance,
                                  careProgram: line.careProgram,
                                  lockerCode: line.lockerCode,
                                ),
                                if (line.instructions.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                      line.instructions,
                                      style: const TextStyle(
                                        color: AppColors.ink,
                                        fontSize: 12,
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.navy,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: Text(context.localize('Fermer')),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
