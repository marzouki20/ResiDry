import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/services/loyalty_service.dart';
import '../../localization/laundry_locale.dart';

class LaundryLoyaltyCard extends StatelessWidget {
  const LaundryLoyaltyCard({super.key, required this.loyalty});
  final LaundryLoyalty loyalty;

  @override
  Widget build(BuildContext context) {
    const goal = LoyaltyService.washesPerReward;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [AppColors.navy, Color(0xFF1F4B7A)],
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr(
                    fr: 'Carte de fidélité',
                    en: 'Loyalty card',
                    ar: 'بطاقة الولاء',
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${loyalty.stamps}/$goal',
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (var i = 0; i < goal; i++)
                Expanded(
                  child: Container(
                    height: 10,
                    margin: const EdgeInsetsDirectional.only(end: 4),
                    decoration: BoxDecoration(
                      color: i < loyalty.stamps
                          ? AppColors.cyan
                          : Colors.white.withValues(alpha: .2),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            loyalty.available > 0
                ? context.tr(
                    fr: 'Lavages offerts disponibles : ${loyalty.available}',
                    en: 'Free washes available: ${loyalty.available}',
                    ar: 'الغسلات المجانية المتاحة: ${loyalty.available}',
                  )
                : context.tr(
                    fr: 'Le lavage suivant est offert après $goal livraisons.',
                    en: 'Get a free wash after $goal deliveries.',
                    ar: 'احصل على غسيل مجاني بعد $goal طلبات مسلّمة.',
                  ),
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    );
  }
}
