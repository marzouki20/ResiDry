import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/repositories/laundry_repository.dart';
import '../../domain/models/laundry_rating.dart';
import '../../localization/laundry_locale.dart';
import 'laundry_design.dart';
import 'laundry_messages.dart';

const _gold = Color(0xFFE5A520);

class LaundryStars extends StatelessWidget {
  const LaundryStars({super.key, required this.stars, this.size = 20});
  final int stars;
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '$stars/5',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            i <= stars ? Icons.star_rounded : Icons.star_outline_rounded,
            size: size,
            color: _gold,
          ),
      ],
    ),
  );
}

class LaundryRatingView extends StatelessWidget {
  const LaundryRatingView({
    super.key,
    required this.rating,
    this.showResident = false,
  });
  final LaundryRating rating;
  final bool showResident;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LaundryStars(stars: rating.stars),
      if (showResident)
        Text(
          '${rating.residentName} · ${laundryDay(rating.createdAt)}',
          style: const TextStyle(color: AppColors.muted, fontSize: 12),
        ),
      if (rating.comment.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(rating.comment),
        ),
    ],
  );
}

class LaundryRatingDialog extends StatefulWidget {
  const LaundryRatingDialog({
    super.key,
    required this.repository,
    required this.laundryId,
  });
  final LaundryRepository repository;
  final String laundryId;
  @override
  State<LaundryRatingDialog> createState() => _LaundryRatingDialogState();
}

class _LaundryRatingDialogState extends State<LaundryRatingDialog> {
  final _comment = TextEditingController();
  int _stars = 0;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.rateRequest(
        widget.laundryId,
        stars: _stars,
        comment: _comment.text,
      );
      if (mounted) Navigator.pop(context, true);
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
    title: Text(
      context.tr(
        fr: 'Votre avis',
        en: 'How did we do?',
        ar: 'ما رأيك في الخدمة؟',
      ),
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              child: Row(
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      key: ValueKey('star-$i'),
                      tooltip: '$i/5',
                      iconSize: 38,
                      color: _gold,
                      onPressed: _busy
                          ? null
                          : () => setState(() => _stars = i),
                      icon: Icon(
                        i <= _stars
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _comment,
              enabled: !_busy,
              maxLength: 500,
              maxLines: 3,
              decoration: laundryFieldDecoration(
                label: context.tr(
                  fr: 'Commentaire (facultatif)',
                  en: 'Comment (optional)',
                  ar: 'تعليق (اختياري)',
                ),
              ),
            ),
            if (_error != null)
              Text(
                laundryMessage(context, _error!),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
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
        onPressed: _busy || _stars == 0 ? null : _send,
        child: Text(context.tr(fr: 'Envoyer', en: 'Send', ar: 'إرسال')),
      ),
    ],
  );
}
