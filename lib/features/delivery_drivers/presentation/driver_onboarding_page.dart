import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/app_theme.dart';
import '../../../database/firebase_connection.dart';
import '../../auth/presentation/auth_screen.dart';
import '../data/driver_contract_repository.dart';
import '../data/driver_document_storage.dart';
import '../data/driver_location_service.dart';
import '../domain/driver_documents.dart';
import '../domain/driver_verification.dart';
import 'contract/driver_contract_page.dart';
import 'driver_interface.dart';
import 'onboarding/driver_onboarding_controller.dart';
import 'onboarding/verification_status_view.dart';
import 'onboarding/widgets/document_examples_sheet.dart';
import 'onboarding/widgets/documents_step.dart';
import 'onboarding/widgets/onboarding_steps.dart';
import 'onboarding/zone_picker_page.dart';

/// First-time setup of a driver account, in four synced steps:
/// vehicle → documents → service zone (map) → review and GPS activation.
///
/// The application is then reviewed by an administrator. Approved drivers
/// go straight to [DriverInterface]; pending ones see the review status;
/// rejected ones come back to the documents step to fix what was refused.
class DriverOnboardingPage extends StatefulWidget {
  const DriverOnboardingPage({
    super.key,
    required this.userName,
    this.controller,
    this.locationService = const DriverLocationService(),
  });

  final String userName;
  final DriverOnboardingController? controller;
  final DriverLocationService locationService;

  @override
  State<DriverOnboardingPage> createState() => _DriverOnboardingPageState();
}

class _DriverOnboardingPageState extends State<DriverOnboardingPage> {
  static const _stepLabels = ['Véhicule', 'Documents', 'Zone', 'Activation'];
  static const _lastStep = 3;

  /// Smallest side, in pixels, for a document photo to stay readable.
  static const _minDocumentSide = 600;
  static const _minSelfieSide = 400;
  static const _maxPhotoBytes = 15 * 1024 * 1024;

  final _picker = ImagePicker();

  late final DriverOnboardingController _controller =
      widget.controller ?? DriverOnboardingController();
  // Created once the saved draft is loaded, so it opens on the saved step.
  PageController _pageController = PageController();

  GpsState _gpsState = GpsState.idle;
  String? _gpsMessage;
  LocationIssue? _gpsIssue;
  double? _latitude;
  double? _longitude;
  bool _saving = false;
  int _shownStep = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncPage);
    _controller.load().then((_) {
      if (!mounted) return;
      if (_controller.verification.status == VerificationStatus.approved) {
        _openDriverSpace();
      } else if (!_controller.submitted) {
        _shownStep = _controller.step;
        _pageController.dispose();
        setState(() {
          _pageController = PageController(initialPage: _shownStep);
        });
        _askLocationOnZoneStep();
      }
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_syncPage);
    if (widget.controller == null) _controller.dispose();
    _pageController.dispose();
    super.dispose();
  }

  /// Keeps the visible page in sync with the controller's step.
  void _syncPage() {
    if (_controller.loading || _controller.step == _shownStep) return;
    _shownStep = _controller.step;
    FocusScope.of(context).unfocus();
    _askLocationOnZoneStep();
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        _shownStep,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// The zone step starts by turning location on (Android shows its
  /// « Précision de la localisation » dialog).
  void _askLocationOnZoneStep() {
    if (_controller.step == DriverOnboardingController.zoneStep &&
        _gpsState == GpsState.idle) {
      _activateGps();
    }
  }

  Future<void> _openLocationSettings() =>
      _gpsIssue == LocationIssue.serviceDisabled
      ? widget.locationService.openLocationSettings()
      : widget.locationService.openSettings();

  Future<void> _editZone() async {
    final zone = await ZonePickerPage.open(
      context,
      initialZone: _controller.draft.zone,
      vehicle: _controller.draft.vehicle,
      startPosition: _latitude == null ? null : LatLng(_latitude!, _longitude!),
    );
    if (zone != null) _controller.setZone(zone);
  }

  Future<void> _activateGps() async {
    setState(() {
      _gpsState = GpsState.checking;
      _gpsMessage = null;
      _gpsIssue = null;
    });
    final result = await widget.locationService.currentPosition();
    if (!mounted) return;
    setState(() {
      if (result.ok) {
        _latitude = result.position!.latitude;
        _longitude = result.position!.longitude;
        _gpsState = GpsState.granted;
        _gpsIssue = null;
        final zone = _controller.draft.zone;
        final inside = zone?.contains(_latitude!, _longitude!) ?? true;
        _gpsMessage = inside
            ? 'Localisation activée. Vous êtes dans votre zone.'
            : 'Localisation activée. Vous êtes actuellement hors de votre zone.';
      } else {
        _gpsState = GpsState.failed;
        _gpsIssue = result.issue;
        _gpsMessage = result.issue!.message;
      }
    });
    _controller.setLocationReady(result.ok);
  }

  /// Shows the good and bad photo examples with the camera and gallery
  /// buttons, then checks the photo before keeping it. The selfie goes
  /// straight to the front camera.
  Future<void> _pickDocument(DocumentKind kind, DocumentSide side) async {
    final source = kind.cameraOnly
        ? ImageSource.camera
        : await DocumentExamplesSheet.show(
            context,
            subtitle: '${kind.label} · ${side.label}',
            withActions: true,
          );
    if (source == null || !mounted) return;

    final XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: source,
        maxWidth: 2400,
        maxHeight: 2400,
        imageQuality: 85,
        preferredCameraDevice: kind == DocumentKind.selfie
            ? CameraDevice.front
            : CameraDevice.rear,
      );
    } catch (_) {
      if (mounted) {
        _snack('Impossible d’ouvrir l’appareil photo ou la galerie.');
      }
      return;
    }
    if (picked == null || !mounted) return;

    final problem = await _photoProblem(picked, kind);
    if (!mounted) return;
    if (problem != null) {
      _snack(problem);
      return;
    }
    await _controller.addPhoto(kind, side, picked.path);
  }

  /// Basic quality checks done on the phone. Readability, glare and
  /// authenticity are then checked by an administrator.
  Future<String?> _photoProblem(XFile file, DocumentKind kind) async {
    if (!DriverDocumentStorage.isSupportedFormat(file.path)) {
      return 'Format non accepté. Utilisez une photo JPEG, PNG ou WEBP.';
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > _maxPhotoBytes) {
      return 'Photo trop lourde (15 Mo maximum).';
    }
    try {
      final image = await decodeImageFromList(bytes);
      final shortSide = image.width < image.height ? image.width : image.height;
      image.dispose();
      final min = kind == DocumentKind.selfie
          ? _minSelfieSide
          : _minDocumentSide;
      if (shortSide < min) {
        return 'Photo trop petite ou trop éloignée. Rapprochez-vous du '
            'document pour qu’il remplisse l’image.';
      }
    } catch (_) {
      return 'Cette image est illisible. Reprenez la photo.';
    }
    return null;
  }

  Future<void> _finish() async {
    if (_gpsState != GpsState.granted) {
      _snack('Activez la localisation pour terminer.');
      return;
    }
    if (!_controller.documentsComplete ||
        !(_controller.compliance?.ok ?? false)) {
      _snack('Votre dossier est incomplet.');
      _controller.goTo(DriverOnboardingController.documentsStep);
      return;
    }
    setState(() => _saving = true);
    try {
      await _controller.submit(
        fullName: widget.userName,
        latitude: _latitude!,
        longitude: _longitude!,
      );
      if (mounted) setState(() => _saving = false);
    } on FirebaseException catch (error) {
      debugPrint('Driver application not sent: ${error.code} ${error.message}');
      if (mounted) {
        setState(() => _saving = false);
        _snack(
          error.code == 'permission-denied'
              ? 'Envoi refusé par Firebase (règles Firestore).'
              : 'Envoi impossible. Vérifiez votre connexion.',
        );
      }
    } catch (error) {
      debugPrint('Driver application not sent: $error');
      if (mounted) {
        setState(() => _saving = false);
        _snack(
          error is StateError
              ? 'Session expirée : reconnectez-vous puis renvoyez le dossier.'
              : 'Envoi impossible. Vérifiez votre connexion.',
        );
      }
    }
  }

  void _onDecision(DriverVerification verification) {
    if (verification.status == VerificationStatus.approved) {
      _openDriverSpace();
    } else {
      // Rejected: start again from what was sent, with the refusals shown.
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => DriverOnboardingPage(
            userName: widget.userName,
            locationService: widget.locationService,
          ),
        ),
      );
    }
  }

  Future<void> _logout() async {
    if (Firebase.apps.isNotEmpty) {
      try {
        await FirebaseConnection.auth.signOut();
      } catch (_) {
        // Leave anyway: the sign-in screen handles a stale session.
      }
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const AuthScreen()),
      (route) => false,
    );
  }

  /// Approved driver: the contract must be signed before the driver
  /// space opens (like the agreement step of delivery platforms).
  Future<void> _openDriverSpace() async {
    final contracts = DriverContractRepository();
    ContractState? contract;
    if (contracts.available) {
      try {
        contract = await contracts.load();
      } catch (error) {
        debugPrint('Contract not loaded: $error');
      }
    }
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final userName = widget.userName;
    Route<void> space() => PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 450),
      pageBuilder: (_, _, _) => DriverInterface(userName: userName),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    if (contract != null && !contract.signed) {
      navigator.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => DriverContractPage(
            repository: contracts,
            onSigned: () => navigator.pushReplacement(space()),
            onLogout: () async {
              try {
                await FirebaseConnection.auth.signOut();
              } catch (_) {}
              navigator.pushAndRemoveUntil(
                MaterialPageRoute<void>(builder: (_) => const AuthScreen()),
                (route) => false,
              );
            },
          ),
        ),
      );
      return;
    }
    navigator.pushReplacement(space());
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        if (_controller.loading ||
            _controller.verification.status == VerificationStatus.approved) {
          return const Scaffold(
            backgroundColor: AppColors.canvas,
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (_controller.submitted) {
          return VerificationStatusView(
            userName: widget.userName,
            updates: _controller.repository.watchVerification(),
            onDecision: _onDecision,
            onLogout: _logout,
          );
        }
        final step = _controller.step;
        return PopScope(
          canPop: step == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _controller.back();
          },
          child: Scaffold(
            backgroundColor: AppColors.canvas,
            body: SafeArea(
              child: Column(
                children: [
                  _Header(
                    step: step,
                    labels: _stepLabels,
                    onBack: step > 0 ? _controller.back : null,
                    onStepTap: (index) {
                      if (index < step) _controller.goTo(index);
                    },
                  ),
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        VehicleStep(
                          draft: _controller.draft,
                          onVehicle: _controller.selectVehicle,
                          onCapacity: _controller.setCapacity,
                        ),
                        DocumentsStep(
                          controller: _controller,
                          onPick: _pickDocument,
                          onShowExamples: () =>
                              DocumentExamplesSheet.show(context),
                        ),
                        ZoneStep(
                          zone: _controller.draft.zone,
                          vehicle: _controller.draft.vehicle,
                          gpsState: _gpsState,
                          gpsMessage: _gpsMessage,
                          gpsIssue: _gpsIssue,
                          onActivateGps: _activateGps,
                          onOpenSettings: _openLocationSettings,
                          onEdit: _editZone,
                        ),
                        ActivationStep(
                          userName: widget.userName,
                          draft: _controller.draft,
                          gpsState: _gpsState,
                          gpsMessage: _gpsMessage,
                          onActivateGps: _activateGps,
                          onOpenSettings: _openLocationSettings,
                          onEditStep: _controller.goTo,
                        ),
                      ],
                    ),
                  ),
                  _Footer(
                    last: step == _lastStep,
                    enabled: step < _lastStep
                        ? _controller.canContinue
                        : _gpsState == GpsState.granted,
                    saving: _saving,
                    hint: step < _lastStep
                        ? _controller.blockingHint
                        : _gpsState != GpsState.granted
                        ? 'Activez la localisation pour envoyer votre dossier'
                        : null,
                    onPressed: step < _lastStep ? _controller.next : _finish,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.step,
    required this.labels,
    required this.onBack,
    required this.onStepTap,
  });

  final int step;
  final List<String> labels;
  final VoidCallback? onBack;
  final ValueChanged<int> onStepTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 24, 16),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 48,
                child: onBack == null
                    ? null
                    : IconButton(
                        tooltip: 'Étape précédente',
                        onPressed: onBack,
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: AppColors.navy,
                        ),
                      ),
              ),
              Expanded(
                child: Text(
                  'Étape ${step + 1} sur ${labels.length}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 24),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Row(
              children: [
                for (var i = 0; i < labels.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: () => onStepTap(i),
                      borderRadius: BorderRadius.circular(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            height: 6,
                            decoration: BoxDecoration(
                              color: i <= step
                                  ? AppColors.cyan
                                  : AppColors.line,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              if (i < step)
                                const Padding(
                                  padding: EdgeInsets.only(right: 4),
                                  child: Icon(
                                    Icons.check_rounded,
                                    size: 14,
                                    color: AppColors.cyan,
                                  ),
                                ),
                              Flexible(
                                child: Text(
                                  labels[i],
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: i == step
                                        ? AppColors.navy
                                        : AppColors.muted,
                                    fontWeight: i == step
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.last,
    required this.enabled,
    required this.saving,
    required this.hint,
    required this.onPressed,
  });

  final bool last;
  final bool enabled;
  final bool saving;
  final String? hint;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: hint == null
                ? const SizedBox(height: 0)
                : Padding(
                    key: ValueKey(hint),
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      hint!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.navy,
              disabledBackgroundColor: AppColors.line,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: enabled && !saving ? onPressed : null,
            child: saving
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    last ? 'Envoyer mon dossier' : 'Continuer',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
