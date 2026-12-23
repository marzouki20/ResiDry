import 'package:flutter/material.dart';

import '../../localization/laundry_locale.dart';
import '../../../../core/theme/app_theme.dart';
import 'laundry_design.dart';

const laundryCareFinishes = ['folded', 'hanger'];
const laundryCareFragrances = [
  'neutral',
  'orange_blossom',
  'lavender',
  'alpine',
];
const laundryCarePrograms = ['standard', 'delicate_steam', 'stain_care'];
const laundryResidenceLockers = [
  'C-008',
  'C-012',
  'C-017',
  'C-019',
  'C-024',
  'C-031',
];

String laundryCareFinishLabel(BuildContext context, String code) =>
    switch (code) {
      'hanger' => context.tr(
        fr: 'Sur cintre (housse)',
        en: 'On hanger (cover)',
        ar: 'على علاقة (غلاف)',
      ),
      _ => context.tr(
        fr: 'Plié (papier de soie)',
        en: 'Folded (tissue paper)',
        ar: 'مطوي (ورق حريري)',
      ),
    };

String laundryFragranceLabel(BuildContext context, String code) =>
    switch (code) {
      'orange_blossom' => context.tr(
        fr: 'Fleur d’oranger',
        en: 'Orange blossom',
        ar: 'زهر البرتقال',
      ),
      'lavender' => context.tr(fr: 'Lavande bio', en: 'Lavender', ar: 'خزامى'),
      'alpine' => context.tr(
        fr: 'Fraîcheur alpine',
        en: 'Alpine breeze',
        ar: 'انتعاش جبلي',
      ),
      _ => context.tr(
        fr: 'Hypoallergénique',
        en: 'Hypoallergenic',
        ar: 'بدون عطر',
      ),
    };

String laundryCareProgramLabel(BuildContext context, String code) =>
    switch (code) {
      'delicate_steam' => context.tr(
        fr: 'Vapeur délicate',
        en: 'Delicate steam',
        ar: 'بخار لطيف',
      ),
      'stain_care' => context.tr(
        fr: 'Soin anti-tâche',
        en: 'Stain treatment',
        ar: 'معالجة البقع',
      ),
      _ => context.tr(
        fr: 'Soin standard',
        en: 'Standard care',
        ar: 'عناية قياسية',
      ),
    };

/// Appends structured care/locker preferences into server instructions when set,
/// keeping backward compatibility with the backend Line schema.
String encodeLaundryCareInstructions(
  String baseInstructions, {
  String? careFinish,
  String? fragrance,
  String? careProgram,
  String? lockerCode,
}) {
  final clean = stripLaundryCareTag(baseInstructions);
  final tags = <String>[
    if (careFinish != null && careFinish.isNotEmpty) 'finish=$careFinish',
    if (fragrance != null && fragrance.isNotEmpty) 'scent=$fragrance',
    if (careProgram != null && careProgram.isNotEmpty) 'care=$careProgram',
    if (lockerCode != null && lockerCode.isNotEmpty) 'locker=$lockerCode',
  ];
  if (tags.isEmpty) return clean;
  final block = '[Care: ${tags.join(', ')}]';
  return clean.isEmpty ? block : '$clean\n$block';
}

final _careTagPattern = RegExp(r'\s*\[Care:\s*([^\]]+)\]\s*$');

String stripLaundryCareTag(String instructions) =>
    instructions.replaceFirst(_careTagPattern, '').trim();

({
  String instructions,
  String? careFinish,
  String? fragrance,
  String? careProgram,
  String? lockerCode,
})
parseLaundryCareInstructions(String raw) {
  final match = _careTagPattern.firstMatch(raw);
  if (match == null) {
    return (
      instructions: raw,
      careFinish: null,
      fragrance: null,
      careProgram: null,
      lockerCode: null,
    );
  }
  String? finish, scent, care, locker;
  for (final part in match.group(1)!.split(',')) {
    final kv = part.trim().split('=');
    if (kv.length != 2) continue;
    switch (kv[0].trim()) {
      case 'finish':
        finish = kv[1].trim();
      case 'scent':
        scent = kv[1].trim();
      case 'care':
        care = kv[1].trim();
      case 'locker':
        locker = kv[1].trim();
    }
  }
  return (
    instructions: stripLaundryCareTag(raw),
    careFinish: finish,
    fragrance: scent,
    careProgram: care,
    lockerCode: locker,
  );
}

class LaundryCareSelector extends StatelessWidget {
  const LaundryCareSelector({
    super.key,
    required this.careFinish,
    required this.fragrance,
    required this.careProgram,
    required this.lockerCode,
    required this.enabled,
    required this.onChanged,
  });

  final String? careFinish;
  final String? fragrance;
  final String? careProgram;
  final String? lockerCode;
  final bool enabled;
  final void Function({
    String? careFinish,
    String? fragrance,
    String? careProgram,
    String? lockerCode,
  })
  onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LaundryPalette.plum.withValues(alpha: .18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_outlined,
                size: 16,
                color: LaundryPalette.plum,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.tr(
                    fr: 'Soin et casier (facultatif)',
                    en: 'Care and locker (optional)',
                    ar: 'عناية فاخرة وخزانة (اختياري)',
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
          const SizedBox(height: 8),
          Text(
            context.tr(fr: 'Finition', en: 'Finish', ar: 'التشطيب'),
            style: const TextStyle(color: AppColors.muted, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final code in laundryCareFinishes)
                ChoiceChip(
                  label: Text(
                    laundryCareFinishLabel(context, code),
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: careFinish == code,
                  onSelected: !enabled
                      ? null
                      : (selected) => onChanged(
                          careFinish: selected ? code : null,
                          fragrance: fragrance,
                          careProgram: careProgram,
                          lockerCode: lockerCode,
                        ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            context.tr(fr: 'Parfum du linge', en: 'Fragrance', ar: 'العطر'),
            style: const TextStyle(color: AppColors.muted, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final code in laundryCareFragrances)
                ChoiceChip(
                  label: Text(
                    laundryFragranceLabel(context, code),
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: fragrance == code,
                  onSelected: !enabled
                      ? null
                      : (selected) => onChanged(
                          careFinish: careFinish,
                          fragrance: selected ? code : null,
                          careProgram: careProgram,
                          lockerCode: lockerCode,
                        ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            context.tr(
              fr: 'Traitement spécial',
              en: 'Special care',
              ar: 'معالجة خاصة',
            ),
            style: const TextStyle(color: AppColors.muted, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final code in laundryCarePrograms)
                ChoiceChip(
                  label: Text(
                    laundryCareProgramLabel(context, code),
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: careProgram == code,
                  onSelected: !enabled
                      ? null
                      : (selected) => onChanged(
                          careFinish: careFinish,
                          fragrance: fragrance,
                          careProgram: selected ? code : null,
                          lockerCode: lockerCode,
                        ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String?>(
            initialValue: laundryResidenceLockers.contains(lockerCode)
                ? lockerCode
                : null,
            isExpanded: true,
            decoration: laundryFieldDecoration(
              icon: Icons.door_front_door_outlined,
              label: context.tr(
                fr: 'Casier connecté (facultatif)',
                en: 'Smart locker (optional)',
                ar: 'الخزانة الذكية (اختياري)',
              ),
            ),
            items: [
              DropdownMenuItem<String?>(
                value: null,
                child: Text(
                  context.tr(
                    fr: 'Aucun casier précisé',
                    en: 'No locker selected',
                    ar: 'بدون تحديد خزانة',
                  ),
                ),
              ),
              for (final code in laundryResidenceLockers)
                DropdownMenuItem<String?>(
                  value: code,
                  child: Text(
                    context.tr(
                      fr: 'Casier $code',
                      en: 'Locker $code',
                      ar: 'خزانة $code',
                    ),
                  ),
                ),
            ],
            onChanged: !enabled
                ? null
                : (value) => onChanged(
                    careFinish: careFinish,
                    fragrance: fragrance,
                    careProgram: careProgram,
                    lockerCode: value,
                  ),
          ),
        ],
      ),
    );
  }
}

class LaundryCareBadges extends StatelessWidget {
  const LaundryCareBadges({
    super.key,
    this.careFinish,
    this.fragrance,
    this.careProgram,
    this.lockerCode,
  });

  final String? careFinish;
  final String? fragrance;
  final String? careProgram;
  final String? lockerCode;

  @override
  Widget build(BuildContext context) {
    final badges = <(IconData, String, Color)>[
      if (lockerCode != null && lockerCode!.isNotEmpty)
        (
          Icons.door_front_door_outlined,
          context.tr(
            fr: 'Casier $lockerCode',
            en: 'Locker $lockerCode',
            ar: 'خزانة $lockerCode',
          ),
          AppColors.navy,
        ),
      if (careFinish != null && careFinish!.isNotEmpty)
        (
          careFinish == 'hanger'
              ? Icons.checkroom_outlined
              : Icons.layers_outlined,
          laundryCareFinishLabel(context, careFinish!),
          LaundryPalette.plum,
        ),
      if (fragrance != null && fragrance!.isNotEmpty)
        (
          Icons.spa_outlined,
          laundryFragranceLabel(context, fragrance!),
          LaundryPalette.teal,
        ),
      if (careProgram != null && careProgram!.isNotEmpty)
        (
          Icons.auto_awesome_outlined,
          laundryCareProgramLabel(context, careProgram!),
          LaundryPalette.terracotta,
        ),
    ];
    if (badges.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (icon, text, color) in badges)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .09),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: color.withValues(alpha: .2)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 13, color: color),
                  const SizedBox(width: 5),
                  Text(
                    text,
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
