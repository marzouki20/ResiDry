import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_theme.dart';
import 'laundry_translations.dart';

/// Language of the Laundry feature only: English by default, French or Arabic
/// on request. The rest of the team's application is not affected.
class LaundryLanguageController extends ChangeNotifier {
  LaundryLanguageController._();
  static final instance = LaundryLanguageController._();

  static const languages = {'en': 'English', 'fr': 'Français', 'ar': 'العربية'};
  static const _key = 'laundry_language';

  String _language = 'en';
  bool _restored = false;
  String get language => _language;

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      if (languages.containsKey(saved) && saved != _language) {
        _language = saved!;
        notifyListeners();
      }
    } catch (_) {
      // Preferences are optional: English stays usable without them.
    }
  }

  Future<void> select(String language) async {
    if (!languages.containsKey(language)) {
      throw ArgumentError.value(language, 'language', 'Unsupported language');
    }
    _restored = true;
    if (_language == language) return;
    _language = language;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setString(_key, language);
    } catch (_) {
      // The choice still applies until the application closes.
    }
  }
}

/// Gives a Laundry route its language and its reading direction.
class LaundryLocalized extends StatelessWidget {
  const LaundryLocalized({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: LaundryLanguageController.instance,
    builder: (context, child) {
      final language = LaundryLanguageController.instance.language;
      return _LaundryLanguage(
        language: language,
        child: Directionality(
          textDirection: language == 'ar'
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: Theme(data: _laundryTheme(Theme.of(context)), child: child!),
        ),
      );
    },
    child: child,
  );
}

/// One look for every Laundry page and dialog. Only colours and shapes change,
/// and only below this widget: the team's own screens keep their theme.
ThemeData _laundryTheme(ThemeData base) => base.copyWith(
  colorScheme: base.colorScheme.copyWith(
    primary: AppColors.navy,
    onPrimary: Colors.white,
    secondaryContainer: const Color(0xFFDDF3FA),
    onSecondaryContainer: AppColors.navy,
    onSurface: const Color(0xFF1B2A4E),
  ),
  appBarTheme: AppBarTheme(
    backgroundColor: AppColors.cream,
    surfaceTintColor: Colors.transparent,
    foregroundColor: AppColors.navy,
    titleTextStyle: base.textTheme.titleLarge?.copyWith(
      color: AppColors.navy,
      fontSize: 20,
      fontWeight: FontWeight.w800,
    ),
  ),
  dialogTheme: DialogThemeData(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    titleTextStyle: base.textTheme.titleLarge?.copyWith(
      color: AppColors.navy,
      fontSize: 20,
      fontWeight: FontWeight.w800,
    ),
  ),
  cardTheme: CardThemeData(
    color: Colors.white,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: AppColors.line),
    ),
  ),
  chipTheme: base.chipTheme.copyWith(
    backgroundColor: Colors.white,
    side: const BorderSide(color: AppColors.line),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(64, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  ),
);

class _LaundryLanguage extends InheritedWidget {
  const _LaundryLanguage({required this.language, required super.child});
  final String language;
  @override
  bool updateShouldNotify(_LaundryLanguage old) => old.language != language;
}

/// Pushed routes and dialogs live above the page that opens them, so each one
/// receives the language scope itself.
MaterialPageRoute<void> laundryRoute(Widget Function() page) =>
    MaterialPageRoute<void>(
      builder: (_) => LaundryLocalized(child: Builder(builder: (_) => page())),
    );

Future<T?> showLaundryDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showDialog<T>(
  context: context,
  builder: (_) => LaundryLocalized(child: Builder(builder: builder)),
);

extension LaundryLocalizedContext on BuildContext {
  String get laundryLanguage =>
      dependOnInheritedWidgetOfExactType<_LaundryLanguage>()?.language ??
      LaundryLanguageController.instance.language;

  String tr({required String en, required String fr, required String ar}) =>
      switch (laundryLanguage) {
        'fr' => fr,
        'ar' => ar,
        _ => en,
      };

  /// Translates a catalogue entry identified by its French text.
  String localize(String source) {
    final entry = laundryTranslations[source];
    return entry == null ? source : tr(fr: source, en: entry.$1, ar: entry.$2);
  }
}

/// Unambiguous in the three languages, without extra localization packages.
String laundryDay(DateTime date) {
  final local = date.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year}';
}

String laundryDateTime(DateTime date) {
  final local = date.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${laundryDay(date)} · ${two(local.hour)}:${two(local.minute)}';
}
