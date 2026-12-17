import 'package:flutter/material.dart';

import 'driver_onboarding_draft.dart';

/// Which side of a document a photo shows.
enum DocumentSide {
  front('front', 'Recto'),
  back('back', 'Verso'),
  single('single', 'Photo');

  const DocumentSide(this.id, this.label);

  final String id;
  final String label;

  static DocumentSide? fromId(String? id) {
    for (final side in values) {
      if (side.id == id) return side;
    }
    return null;
  }
}

/// Documents a driver can be asked for. `id` is the value stored in
/// Firestore and used in the Storage file name.
enum DocumentKind {
  idCard(
    'id_card',
    'Carte d’identité (CIN)',
    'Recto et verso de la carte originale, en entier et lisibles.',
    Icons.badge_outlined,
    [DocumentSide.front, DocumentSide.back],
  ),
  selfie(
    'selfie',
    'Selfie de vérification',
    'Votre visage de face, sans lunettes ni casquette, bien éclairé.',
    Icons.face_rounded,
    [DocumentSide.single],
    cameraOnly: true,
  ),
  licence(
    'driving_licence',
    'Permis de conduire',
    'Recto et verso. La catégorie et la date de validité doivent être lisibles.',
    Icons.credit_card_rounded,
    [DocumentSide.front, DocumentSide.back],
  ),
  registration(
    'vehicle_registration',
    'Carte grise',
    'Recto et verso. Le PTAC et le poids à vide doivent être lisibles.',
    Icons.description_outlined,
    [DocumentSide.front, DocumentSide.back],
  ),
  insurance(
    'insurance',
    'Attestation d’assurance',
    'Attestation en cours de validité, au nom du véhicule déclaré.',
    Icons.verified_user_outlined,
    [DocumentSide.single],
  ),
  inspection(
    'technical_inspection',
    'Visite technique',
    'Dernier certificat de visite technique du véhicule.',
    Icons.fact_check_outlined,
    [DocumentSide.single],
  );

  const DocumentKind(
    this.id,
    this.label,
    this.hint,
    this.icon,
    this.sides, {
    this.cameraOnly = false,
  });

  final String id;
  final String label;
  final String hint;
  final IconData icon;
  final List<DocumentSide> sides;

  /// The selfie must be taken live, never picked from the gallery.
  final bool cameraOnly;

  static DocumentKind? fromId(String? id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return null;
  }

  /// Documents required for each vehicle, as delivery platforms do:
  /// identity for everyone, then licence and vehicle papers for motorised
  /// vehicles, and the technical inspection for utility vans.
  static List<DocumentKind> requiredFor(VehicleType? vehicle) =>
      switch (vehicle) {
        null => const [],
        VehicleType.bike => const [idCard, selfie],
        VehicleType.motorbike || VehicleType.car => const [
          idCard,
          selfie,
          licence,
          registration,
          insurance,
        ],
        VehicleType.van => const [
          idCard,
          selfie,
          licence,
          registration,
          insurance,
          inspection,
        ],
      };
}

/// Key of one photo, e.g. `id_card_front`. Used in the draft, in Firestore
/// and in the Storage file name.
String documentKey(DocumentKind kind, DocumentSide side) =>
    '${kind.id}_${side.id}';

/// One photo of one side of a document.
class DocumentPhoto {
  const DocumentPhoto({
    required this.kind,
    required this.side,
    this.localPath,
    this.storagePath,
  });

  final DocumentKind kind;
  final DocumentSide side;

  /// File on the phone, shown as a preview while it exists.
  final String? localPath;

  /// Path in Firebase Storage once uploaded.
  final String? storagePath;

  String get key => documentKey(kind, side);
  bool get uploaded => storagePath != null;

  Map<String, dynamic> toJson() => {
    'kind': kind.id,
    'side': side.id,
    'local_path': localPath,
    'storage_path': storagePath,
  };

  static DocumentPhoto? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = DocumentKind.fromId(json['kind'] as String?);
    final side = DocumentSide.fromId(json['side'] as String?);
    if (kind == null || side == null) return null;
    return DocumentPhoto(
      kind: kind,
      side: side,
      localPath: json['local_path'] as String?,
      storagePath: json['storage_path'] as String?,
    );
  }
}

/// Driving licence categories that matter for delivery vehicles.
enum LicenceCategory {
  a1('A1'),
  a('A'),
  b('B'),
  c1('C1'),
  c('C');

  const LicenceCategory(this.label);

  final String label;

  static LicenceCategory? fromLabel(String? label) {
    for (final category in values) {
      if (category.label == label) return category;
    }
    return null;
  }
}

const _keep = Object();

/// What the driver reads from their papers. An administrator then checks
/// these values against the photos.
class VehicleDetails {
  const VehicleDetails({
    this.plate,
    this.licenceCategory,
    this.licenceExpiry,
    this.insuranceExpiry,
    this.inspectionExpiry,
    this.ptacKg,
    this.emptyWeightKg,
  });

  /// Registration number, e.g. `245 TU 1234`.
  final String? plate;
  final LicenceCategory? licenceCategory;
  final DateTime? licenceExpiry;
  final DateTime? insuranceExpiry;
  final DateTime? inspectionExpiry;

  /// Poids total autorisé en charge, from the carte grise.
  final int? ptacKg;

  /// Poids à vide, from the carte grise.
  final int? emptyWeightKg;

  VehicleDetails copyWith({
    Object? plate = _keep,
    Object? licenceCategory = _keep,
    Object? licenceExpiry = _keep,
    Object? insuranceExpiry = _keep,
    Object? inspectionExpiry = _keep,
    Object? ptacKg = _keep,
    Object? emptyWeightKg = _keep,
  }) {
    return VehicleDetails(
      plate: identical(plate, _keep) ? this.plate : plate as String?,
      licenceCategory: identical(licenceCategory, _keep)
          ? this.licenceCategory
          : licenceCategory as LicenceCategory?,
      licenceExpiry: identical(licenceExpiry, _keep)
          ? this.licenceExpiry
          : licenceExpiry as DateTime?,
      insuranceExpiry: identical(insuranceExpiry, _keep)
          ? this.insuranceExpiry
          : insuranceExpiry as DateTime?,
      inspectionExpiry: identical(inspectionExpiry, _keep)
          ? this.inspectionExpiry
          : inspectionExpiry as DateTime?,
      ptacKg: identical(ptacKg, _keep) ? this.ptacKg : ptacKg as int?,
      emptyWeightKg: identical(emptyWeightKg, _keep)
          ? this.emptyWeightKg
          : emptyWeightKg as int?,
    );
  }

  Map<String, dynamic> toJson() => {
    'plate': plate,
    'licence_category': licenceCategory?.label,
    'licence_expiry': licenceExpiry?.toIso8601String(),
    'insurance_expiry': insuranceExpiry?.toIso8601String(),
    'inspection_expiry': inspectionExpiry?.toIso8601String(),
    'ptac_kg': ptacKg,
    'empty_weight_kg': emptyWeightKg,
  };

  factory VehicleDetails.fromJson(Object? json) {
    if (json is! Map) return const VehicleDetails();
    DateTime? date(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;
    int? number(Object? value) => value is num ? value.toInt() : null;
    return VehicleDetails(
      plate: json['plate'] as String?,
      licenceCategory: LicenceCategory.fromLabel(
        json['licence_category'] as String?,
      ),
      licenceExpiry: date(json['licence_expiry']),
      insuranceExpiry: date(json['insurance_expiry']),
      inspectionExpiry: date(json['inspection_expiry']),
      ptacKg: number(json['ptac_kg']),
      emptyWeightKg: number(json['empty_weight_kg']),
    );
  }
}

enum IssueSeverity { blocking, warning }

/// One problem found in the driver's papers. `field` names the form field
/// it belongs to, so the form can show it under the right input.
class ComplianceIssue {
  const ComplianceIssue(this.field, this.message, this.severity);

  final String field;
  final String message;
  final IssueSeverity severity;

  bool get blocking => severity == IssueSeverity.blocking;
}

/// Result of [VehicleCompliance.evaluate].
class ComplianceReport {
  const ComplianceReport({
    required this.issues,
    required this.payloadKg,
    required this.maxCapacityKg,
  });

  final List<ComplianceIssue> issues;

  /// Usable load allowed by the carte grise, or null when it does not apply
  /// (bike, motorbike) or is not filled in yet.
  final int? payloadKg;

  /// Highest capacity the driver may declare. For a car or a van it is the
  /// carte grise payload once known; otherwise the vehicle type limit.
  final double maxCapacityKg;

  bool get ok => issues.every((issue) => !issue.blocking);

  List<ComplianceIssue> forField(String field) =>
      issues.where((issue) => issue.field == field).toList();
}

/// Checks the papers against the declared vehicle and capacity.
///
/// These are the automatic checks. An administrator still compares the
/// photos with the entered values before the account is activated.
class VehicleCompliance {
  VehicleCompliance._();

  /// Kept free for the driver in the payload: the carte grise PTAC includes
  /// the people on board.
  static const driverAllowanceKg = 75;

  /// Heaviest PTAC a category B licence allows.
  static const licenceBMaxPtacKg = 3500;

  /// Heaviest PTAC a category C1 licence allows.
  static const licenceC1MaxPtacKg = 7500;

  /// How soon before expiry the driver is warned.
  static const expiryWarning = Duration(days: 30);

  static final _platePatterns = [
    // 245 TU 1234 / 245 تونس 1234
    RegExp(r'^\d{1,3} ?(TU|TUN|تونس) ?\d{1,4}$'),
    // RS 123456 (régime suspensif)
    RegExp(r'^RS ?\d{1,6}$'),
  ];

  static bool needsPapers(VehicleType? vehicle) =>
      vehicle != null && vehicle != VehicleType.bike;

  static bool needsWeights(VehicleType? vehicle) =>
      vehicle == VehicleType.car || vehicle == VehicleType.van;

  static bool needsInspection(VehicleType? vehicle) =>
      vehicle == VehicleType.van;

  static String normalizePlate(String plate) =>
      plate.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');

  static ComplianceReport evaluate({
    required VehicleType vehicle,
    required double capacityKg,
    required VehicleDetails details,
    required DateTime today,
  }) {
    final issues = <ComplianceIssue>[];
    void block(String field, String message) =>
        issues.add(ComplianceIssue(field, message, IssueSeverity.blocking));
    void warn(String field, String message) =>
        issues.add(ComplianceIssue(field, message, IssueSeverity.warning));

    int? payload;
    var maxCapacity = vehicle.maxCapacityKg;

    if (needsPapers(vehicle)) {
      final plate = details.plate == null ? '' : normalizePlate(details.plate!);
      if (plate.isEmpty) {
        block('plate', 'Indiquez l’immatriculation du véhicule.');
      } else if (!_platePatterns.any((pattern) => pattern.hasMatch(plate))) {
        warn('plate', 'Format inhabituel. Il sera vérifié sur la carte grise.');
      }

      _checkDate(
        field: 'licence_expiry',
        value: details.licenceExpiry,
        missing: 'Indiquez la date de fin de validité du permis.',
        expired: 'Votre permis est expiré.',
        soon: 'Votre permis expire bientôt.',
        today: today,
        block: block,
        warn: warn,
      );
      _checkDate(
        field: 'insurance_expiry',
        value: details.insuranceExpiry,
        missing: 'Indiquez la date de fin de l’assurance.',
        expired: 'Votre assurance est expirée.',
        soon: 'Votre assurance expire bientôt.',
        today: today,
        block: block,
        warn: warn,
      );
      if (needsInspection(vehicle)) {
        _checkDate(
          field: 'inspection_expiry',
          value: details.inspectionExpiry,
          missing: 'Indiquez la date de la prochaine visite technique.',
          expired: 'La visite technique n’est plus valide.',
          soon: 'La visite technique arrive à échéance.',
          today: today,
          block: block,
          warn: warn,
        );
      }
    }

    if (needsWeights(vehicle) && capacityKg < vehicle.minCapacityKg) {
      block(
        'capacity',
        'Déclarez au moins ${vehicle.minCapacityKg.toStringAsFixed(0)} kg '
            'de chargement.',
      );
    }

    if (needsWeights(vehicle)) {
      final ptac = details.ptacKg;
      final empty = details.emptyWeightKg;
      if (ptac == null || ptac <= 0) {
        block('ptac', 'Indiquez le PTAC inscrit sur la carte grise.');
      }
      if (empty == null || empty <= 0) {
        block('empty_weight', 'Indiquez le poids à vide de la carte grise.');
      }
      if (ptac != null && empty != null && ptac > 0 && empty > 0) {
        if (ptac <= empty) {
          block(
            'ptac',
            'Le PTAC doit être supérieur au poids à vide. Vérifiez la carte grise.',
          );
        } else {
          payload = ptac - empty - driverAllowanceKg;
          if (payload < vehicle.minCapacityKg) {
            block(
              'capacity',
              'Selon la carte grise, ce véhicule ne peut pas transporter de chargement.',
            );
          } else {
            maxCapacity = payload.toDouble();
            if (capacityKg > payload) {
              block(
                'capacity',
                'La carte grise autorise $payload kg de chargement, '
                    'vous avez déclaré ${capacityKg.toStringAsFixed(0)} kg.',
              );
            }
          }
        }
        if (vehicle == VehicleType.car && ptac > licenceBMaxPtacKg) {
          block(
            'ptac',
            'Plus de 3,5 t : ce n’est pas une voiture. Choisissez « Camionnette ».',
          );
        }
      }
    }

    if (needsPapers(vehicle)) {
      final category = details.licenceCategory;
      final allowed = _allowedCategories(vehicle, details.ptacKg);
      if (category == null) {
        block('licence_category', 'Indiquez la catégorie de votre permis.');
      } else if (!allowed.contains(category)) {
        block(
          'licence_category',
          'Un permis ${category.label} ne permet pas de conduire ce véhicule '
              '(${allowed.map((c) => c.label).join(' ou ')} requis).',
        );
      }
    }

    return ComplianceReport(
      issues: issues,
      payloadKg: payload,
      maxCapacityKg: maxCapacity,
    );
  }

  static Set<LicenceCategory> _allowedCategories(
    VehicleType vehicle,
    int? ptacKg,
  ) {
    if (vehicle == VehicleType.motorbike) {
      return {LicenceCategory.a1, LicenceCategory.a};
    }
    final ptac = ptacKg ?? 0;
    if (ptac > licenceC1MaxPtacKg) return {LicenceCategory.c};
    if (ptac > licenceBMaxPtacKg) {
      return {LicenceCategory.c1, LicenceCategory.c};
    }
    return {LicenceCategory.b, LicenceCategory.c1, LicenceCategory.c};
  }

  static void _checkDate({
    required String field,
    required DateTime? value,
    required String missing,
    required String expired,
    required String soon,
    required DateTime today,
    required void Function(String, String) block,
    required void Function(String, String) warn,
  }) {
    if (value == null) {
      block(field, missing);
      return;
    }
    final day = DateTime(today.year, today.month, today.day);
    if (value.isBefore(day)) {
      block(field, expired);
    } else if (value.isBefore(day.add(expiryWarning))) {
      warn(field, soon);
    }
  }
}
