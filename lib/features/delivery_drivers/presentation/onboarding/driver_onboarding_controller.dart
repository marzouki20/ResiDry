import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../data/ai_assistant_service.dart';

import '../../data/driver_document_storage.dart';
import '../../data/driver_onboarding_repository.dart';
import '../../domain/driver_documents.dart';
import '../../domain/driver_onboarding_draft.dart';
import '../../domain/driver_verification.dart';
import '../../domain/registration_precheck.dart';
import '../../domain/service_zone.dart';
import '../../domain/tunisia.dart';

/// Single source of truth for the onboarding steps (vehicle, documents,
/// zone, activation). Every change is saved as a local draft right away,
/// so steps stay in sync and the driver never loses what they entered.
class DriverOnboardingController extends ChangeNotifier {
  DriverOnboardingController({
    this.repository = const DriverOnboardingRepository(),
    this.storage = const DriverDocumentStorage(),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const stepCount = DriverOnboardingDraft.lastStep + 1;
  static const documentsStep = 1;
  static const zoneStep = 2;

  final DriverOnboardingRepository repository;
  final DriverDocumentStorage storage;
  final DateTime Function() _clock;

  DriverOnboardingDraft _draft = const DriverOnboardingDraft();
  DriverVerification _verification = DriverVerification.none;
  bool _loading = true;
  bool _disposed = false;

  /// Photos being uploaded, by document key.
  final Set<String> _uploading = {};

  /// Last upload error, by document key.
  final Map<String, String> _uploadErrors = {};

  RegistrationPrecheck? _precheck;
  bool _prechecking = false;
  String? _precheckError;

  /// Last AI reading of the carte grise (advice for the administrator).
  RegistrationPrecheck? get precheck => _precheck;
  bool get prechecking => _prechecking;
  String? get precheckError => _precheckError;

  /// The pre-check was done with the values the driver has now.
  bool get precheckCurrent {
    final p = _precheck;
    final vehicle = _draft.vehicle;
    if (p == null || vehicle == null || _draft.capacityKg == null) return false;
    return p.matches(vehicle, _draft.capacityKg!, _draft.details);
  }

  /// Car and van: the AI must have read the carte grise with the values
  /// typed now, and the photo must be usable. Its opinion (conforme,
  /// incohérent…) does not block: an administrator decides.
  bool get precheckPassed {
    if (!VehicleCompliance.needsWeights(_draft.vehicle)) return true;
    return precheckCurrent && _precheck!.verdict != PrecheckVerdict.retakePhoto;
  }

  /// Both sides of the carte grise are there, as files or uploads.
  bool get canPrecheck =>
      VehicleCompliance.needsWeights(_draft.vehicle) &&
      _draft.photo(DocumentKind.registration, DocumentSide.front) != null;

  /// Sends the carte grise photos to the AI (n8n + Gemini), which reads
  /// the PTAC, the empty weight, the plate and the vehicle type and
  /// compares them with what the driver typed. Never blocks the driver.
  Future<void> runPrecheck(AiAssistantService ai) async {
    final vehicle = _draft.vehicle;
    if (vehicle == null || !canPrecheck || _prechecking) return;
    _prechecking = true;
    _precheckError = null;
    _notify();
    try {
      final photos = <Uint8List>[];
      for (final side in DocumentKind.registration.sides) {
        final photo = _draft.photo(DocumentKind.registration, side);
        if (photo == null) continue;
        final local = photo.localPath;
        if (local != null && File(local).existsSync()) {
          photos.add(await File(local).readAsBytes());
        } else if (photo.storagePath != null) {
          photos.add(await storage.bytes(photo.storagePath!));
        }
      }
      _precheck = await ai.precheckRegistration(
        photos: photos,
        vehicle: vehicle,
        capacityKg: _draft.capacityKg ?? vehicle.defaultCapacityKg,
        details: _draft.details,
        now: _clock(),
      );
    } on AiUnavailableException catch (error) {
      _precheckError = error.message;
    } catch (error) {
      debugPrint('Carte grise pre-check failed: $error');
      _precheckError = 'Pré-vérification impossible. Réessayez.';
    } finally {
      _prechecking = false;
      _notify();
    }
  }

  /// Copies the PTAC and empty weight read by the AI into the form.
  void applyPrecheckWeights() {
    final p = _precheck;
    if (p == null) return;
    setDetails(
      _draft.details.copyWith(
        ptacKg: p.readPtacKg ?? _draft.details.ptacKg,
        emptyWeightKg: p.readEmptyWeightKg ?? _draft.details.emptyWeightKg,
      ),
    );
  }

  DriverOnboardingDraft get draft => _draft;
  DriverVerification get verification => _verification;
  int get step => _draft.step;
  bool get loading => _loading;

  /// The application was already sent: the page shows its status instead
  /// of the steps.
  bool get submitted =>
      _verification.status == VerificationStatus.pending ||
      _verification.status == VerificationStatus.approved;

  /// Reasons from the administrator when the application was refused.
  Map<String, String> get rejections =>
      _verification.status == VerificationStatus.rejected
      ? _verification.rejections
      : const {};

  bool isUploading(DocumentKind kind, DocumentSide side) =>
      _uploading.contains(documentKey(kind, side));

  String? uploadError(DocumentKind kind, DocumentSide side) =>
      _uploadErrors[documentKey(kind, side)];

  /// A photo counts once it is safely stored: uploaded when Firebase is
  /// available, on the phone otherwise.
  bool isPhotoReady(DocumentKind kind, DocumentSide side) {
    final photo = _draft.photo(kind, side);
    if (photo == null || isUploading(kind, side)) return false;
    return storage.available ? photo.uploaded : photo.localPath != null;
  }

  int get readyPhotoCount => _draft.requiredPhotos
      .where((photo) => isPhotoReady(photo.$1, photo.$2))
      .length;

  bool get documentsComplete => readyPhotoCount == _draft.requiredPhotos.length;

  /// Automatic checks of the papers, or null before a vehicle is chosen.
  ComplianceReport? get compliance {
    final vehicle = _draft.vehicle;
    if (vehicle == null) return null;
    return VehicleCompliance.evaluate(
      vehicle: vehicle,
      capacityKg: _draft.capacityKg ?? vehicle.defaultCapacityKg,
      details: _draft.details,
      today: _clock(),
    );
  }

  /// The phone's location is on and allowed in this session. Required
  /// before choosing a zone, and checked again after each restart.
  bool get locationReady => _locationReady;
  bool _locationReady = false;

  void setLocationReady(bool ready) {
    if (_locationReady == ready) return;
    _locationReady = ready;
    _notify();
  }

  /// A zone is chosen and its centre is in Tunisia.
  bool get hasValidZone {
    final zone = _draft.zone;
    return zone != null && Tunisia.contains(zone.latitude, zone.longitude);
  }

  bool get canContinue => switch (step) {
    0 =>
      _draft.hasVehicle &&
          _draft.vehicle!.capacityError(_draft.capacityKg) == null,
    documentsStep =>
      documentsComplete && (compliance?.ok ?? false) && precheckPassed,
    zoneStep => _locationReady && hasValidZone,
    _ => true,
  };

  /// Why the driver cannot continue yet, shown above the button.
  String? get blockingHint {
    if (canContinue) return null;
    return switch (step) {
      0 when _draft.hasVehicle => _draft.vehicle!.capacityError(
        _draft.capacityKg,
      ),
      0 => 'Choisissez un véhicule pour continuer',
      documentsStep when !documentsComplete =>
        '${_draft.requiredPhotos.length - readyPhotoCount} photo(s) à ajouter',
      documentsStep when !(compliance?.ok ?? false) =>
        'Corrigez les informations signalées',
      documentsStep
          when _precheck != null &&
              precheckCurrent &&
              _precheck!.verdict == PrecheckVerdict.retakePhoto =>
        'Reprenez la photo de la carte grise',
      documentsStep => 'Lancez la pré-vérification IA de la carte grise',
      zoneStep when !_locationReady =>
        'Activez la localisation pour choisir votre zone',
      zoneStep => 'Choisissez une zone en Tunisie pour continuer',
      _ => null,
    };
  }

  Future<void> load() async {
    _verification = await repository.loadVerification();
    if (_verification.status == VerificationStatus.rejected) {
      final local = await repository.loadDraft();
      _draft = local.vehicle != null
          ? local
          : repository.draftForResubmission(_verification);
      await repository.saveDraft(_draft);
    } else if (!submitted) {
      _draft = await repository.loadDraft();
    }
    _loading = false;
    _notify();
  }

  void selectVehicle(VehicleType vehicle) {
    final capacity = _draft.vehicle == vehicle && _draft.capacityKg != null
        ? _draft.capacityKg
        : vehicle.defaultCapacityKg;
    _update(_draft.copyWith(vehicle: vehicle, capacityKg: capacity));
  }

  void setCapacity(double kg) => _update(_draft.copyWith(capacityKg: kg));

  /// Lowers the declared capacity to what the carte grise allows.
  void applyMaxCapacity() {
    final report = compliance;
    if (report == null) return;
    final vehicle = _draft.vehicle!;
    final max = report.maxCapacityKg;
    setCapacity(max < vehicle.minCapacityKg ? vehicle.minCapacityKg : max);
  }

  void setDetails(VehicleDetails details) =>
      _update(_draft.copyWith(details: details));

  void setZone(ServiceZone zone) => _update(_draft.copyWith(zone: zone));

  /// Stores a new photo and uploads it when Firebase is available.
  Future<void> addPhoto(
    DocumentKind kind,
    DocumentSide side,
    String localPath,
  ) async {
    final key = documentKey(kind, side);
    _uploadErrors.remove(key);
    _setPhoto(DocumentPhoto(kind: kind, side: side, localPath: localPath));
    if (!storage.available) return;

    _uploading.add(key);
    _notify();
    try {
      final path = await storage.upload(
        kind: kind,
        side: side,
        localPath: localPath,
      );
      // Ignore the result if the driver replaced the photo meanwhile.
      if (_draft.photos[key]?.localPath == localPath) {
        _setPhoto(
          DocumentPhoto(
            kind: kind,
            side: side,
            localPath: localPath,
            storagePath: path,
          ),
        );
      }
    } on FirebaseException catch (error) {
      debugPrint(
        'Document upload failed ($key): ${error.code} ${error.message}',
      );
      _uploadErrors[key] = switch (error.code) {
        'permission-denied' =>
          'Envoi refusé par Firebase : publiez les règles Firestore.',
        'unauthenticated' => 'Session expirée : reconnectez-vous.',
        'unavailable' ||
        'deadline-exceeded' => 'Pas de connexion à Firebase. Réessayez.',
        'resource-exhausted' => 'Quota Firebase dépassé pour aujourd’hui.',
        _ => 'Envoi impossible (${error.code}).',
      };
    } catch (error) {
      debugPrint('Document upload failed ($key): $error');
      _uploadErrors[key] = error is FormatException
          ? 'Photo illisible : reprenez-la.'
          : 'Envoi impossible. Vérifiez votre connexion.';
    } finally {
      _uploading.remove(key);
      _notify();
    }
  }

  /// Sends again a photo whose upload failed.
  Future<void> retryUpload(DocumentKind kind, DocumentSide side) async {
    final path = _draft.photo(kind, side)?.localPath;
    if (path != null) await addPhoto(kind, side, path);
  }

  void goTo(int step) {
    if (step < 0 || step >= stepCount) return;
    _update(_draft.copyWith(step: step));
  }

  void next() {
    if (canContinue) goTo(step + 1);
  }

  void back() => goTo(step - 1);

  /// Sends the application for review.
  Future<void> submit({
    required String fullName,
    required double latitude,
    required double longitude,
  }) async {
    final report = compliance;
    if (report == null || !report.ok || !documentsComplete) {
      throw StateError('The application is not complete.');
    }
    await repository.submitForVerification(
      draft: _draft,
      compliance: report,
      aiPrecheck: precheckCurrent ? _precheck : null,
      fullName: fullName,
      latitude: latitude,
      longitude: longitude,
    );
    _verification = const DriverVerification(
      status: VerificationStatus.pending,
    );
    _notify();
  }

  void _setPhoto(DocumentPhoto photo) {
    _update(_draft.copyWith(photos: {..._draft.photos, photo.key: photo}));
  }

  void _update(DriverOnboardingDraft draft) {
    _draft = draft;
    _notify();
    repository.saveDraft(draft);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
