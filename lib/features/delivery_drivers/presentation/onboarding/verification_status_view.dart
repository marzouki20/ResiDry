import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/driver_verification.dart';

/// Shown once the application is sent, until an administrator decides.
/// Listens to the driver's Firestore document and calls [onDecision] as
/// soon as the status becomes approved or rejected.
class VerificationStatusView extends StatefulWidget {
  const VerificationStatusView({
    super.key,
    required this.userName,
    required this.updates,
    required this.onDecision,
    required this.onLogout,
  });

  final String userName;
  final Stream<DriverVerification> updates;
  final ValueChanged<DriverVerification> onDecision;
  final VoidCallback onLogout;

  @override
  State<VerificationStatusView> createState() => _VerificationStatusViewState();
}

class _VerificationStatusViewState extends State<VerificationStatusView> {
  StreamSubscription<DriverVerification>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = widget.updates.listen((verification) {
      if (verification.status == VerificationStatus.approved ||
          verification.status == VerificationStatus.rejected) {
        widget.onDecision(verification);
      }
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.cyan.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.hourglass_top_rounded,
                      size: 40,
                      color: AppColors.cyan,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Dossier en cours de vérification',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.navy,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Merci ${widget.userName}. Notre équipe contrôle vos '
                    'documents, généralement sous 24 à 48 h. Cette page se met '
                    'à jour automatiquement.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.muted, height: 1.4),
                  ),
                  const SizedBox(height: 28),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: const Column(
                      children: [
                        _TimelineItem(
                          title: 'Dossier envoyé',
                          subtitle: 'Documents et informations reçus.',
                          state: _ItemState.done,
                        ),
                        _TimelineItem(
                          title: 'Vérification des documents',
                          subtitle:
                              'Identité, permis, carte grise et capacité de '
                              'chargement.',
                          state: _ItemState.current,
                        ),
                        _TimelineItem(
                          title: 'Activation du compte',
                          subtitle: 'Vous pourrez recevoir des missions.',
                          state: _ItemState.todo,
                          last: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  OutlinedButton.icon(
                    onPressed: widget.onLogout,
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Se déconnecter'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.navy,
                      side: const BorderSide(color: AppColors.line),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _ItemState { done, current, todo }

class _TimelineItem extends StatelessWidget {
  const _TimelineItem({
    required this.title,
    required this.subtitle,
    required this.state,
    this.last = false,
  });

  final String title;
  final String subtitle;
  final _ItemState state;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      _ItemState.done => const Color(0xFF16A34A),
      _ItemState.current => AppColors.cyan,
      _ItemState.todo => AppColors.line,
    };
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: color,
                child: state == _ItemState.current
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        state == _ItemState.done
                            ? Icons.check_rounded
                            : Icons.circle,
                        size: state == _ItemState.done ? 15 : 6,
                        color: Colors.white,
                      ),
              ),
              if (!last)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: AppColors.line,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: state == _ItemState.todo
                          ? AppColors.muted
                          : AppColors.navy,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
