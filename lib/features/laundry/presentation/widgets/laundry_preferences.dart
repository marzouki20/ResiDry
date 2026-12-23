import 'package:flutter/material.dart';

import '../../data/repositories/laundry_repository.dart';
import '../../domain/models/laundry_account.dart';
import '../../localization/laundry_locale.dart';
import 'laundry_design.dart';
import 'laundry_messages.dart';

class LaundryPreferencesButton extends StatelessWidget {
  const LaundryPreferencesButton({super.key, required this.repository});
  final LaundryRepository repository;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => showLaundryDialog<void>(
      context: context,
      builder: (_) => LaundryPreferencesDialog(repository: repository),
    ),
    icon: const Icon(Icons.notifications_active_outlined),
    label: Text(
      context.tr(fr: 'Notifications', en: 'Notifications', ar: 'الإشعارات'),
    ),
  );
}

class LaundryPreferencesDialog extends StatefulWidget {
  const LaundryPreferencesDialog({super.key, required this.repository});
  final LaundryRepository repository;
  @override
  State<LaundryPreferencesDialog> createState() =>
      _LaundryPreferencesDialogState();
}

class _LaundryPreferencesDialogState extends State<LaundryPreferencesDialog> {
  final _phone = TextEditingController();
  bool _email = true, _sms = false, _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final saved = await widget.repository.getPreferences();
      _email = saved.email;
      _sms = saved.sms;
      _phone.text = saved.phone;
    } catch (_) {
      _error = 'Impossible de charger les demandes.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.savePreferences(
        LaundryPreferences(
          email: _email,
          sms: _sms,
          phone: _phone.text.replaceAll(' ', ''),
        ),
      );
      if (mounted) Navigator.pop(context);
      return;
    } on LaundryException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'Impossible d’enregistrer. Veuillez réessayer.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    title: Text(
      context.tr(
        fr: 'Suivre mon linge',
        en: 'Laundry updates',
        ar: 'تحديثات الغسيل',
      ),
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _email,
              onChanged: _busy ? null : (v) => setState(() => _email = v),
              title: Text(
                context.tr(
                  fr: 'Recevoir un e-mail',
                  en: 'Email me',
                  ar: 'إرسال بريد إلكتروني',
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _sms,
              onChanged: _busy ? null : (v) => setState(() => _sms = v),
              title: Text(
                context.tr(
                  fr: 'Recevoir un SMS',
                  en: 'Text me',
                  ar: 'إرسال رسالة نصية',
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _phone,
              enabled: !_busy,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: laundryFieldDecoration(
                label: context.tr(
                  fr: 'Téléphone',
                  en: 'Phone number',
                  ar: 'رقم الهاتف',
                ),
                helper: '+216XXXXXXXX',
                icon: Icons.phone_outlined,
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  laundryMessage(context, _error!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.localize('Annuler')),
      ),
      FilledButton(
        onPressed: _busy ? null : _save,
        child: Text(context.localize('Enregistrer')),
      ),
    ],
  );
}
