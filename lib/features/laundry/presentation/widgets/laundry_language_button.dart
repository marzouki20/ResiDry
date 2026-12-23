import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../localization/laundry_locale.dart';

/// English, French and Arabic, remembered on the device.
class LaundryLanguageButton extends StatelessWidget {
  const LaundryLanguageButton({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final current = context.laundryLanguage;
    return PopupMenuButton<String>(
      key: const ValueKey('laundry-language'),
      tooltip: context.tr(
        fr: 'Changer de langue',
        en: 'Change language',
        ar: 'تغيير اللغة',
      ),
      initialValue: current,
      onSelected: LaundryLanguageController.instance.select,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      itemBuilder: (_) => [
        for (final entry in LaundryLanguageController.languages.entries)
          CheckedPopupMenuItem(
            value: entry.key,
            checked: entry.key == current,
            child: Text(entry.value),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: compact
            ? null
            : BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.cyan.withValues(alpha: .35),
                ),
              ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.language_rounded, size: 20, color: AppColors.navy),
            const SizedBox(width: 8),
            Text(
              compact
                  ? current.toUpperCase()
                  : LaundryLanguageController.languages[current]!,
              style: const TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
