import 'driver_documents.dart';
import 'driver_onboarding_draft.dart';

/// Overall opinion of the AI on the carte grise.
enum PrecheckVerdict {
  conforme('conforme', 'Conforme'),
  toVerify('a_verifier', 'À vérifier'),
  inconsistent('incoherent', 'Incohérences'),
  retakePhoto('photo_a_reprendre', 'Photo à reprendre');

  const PrecheckVerdict(this.id, this.label);

  final String id;
  final String label;

  static PrecheckVerdict fromId(Object? id) => values.firstWhere(
    (v) => v.id == id,
    orElse: () => PrecheckVerdict.toVerify,
  );
}

enum PrecheckStatus { ok, different, unreadable }

/// One value read on the carte grise, compared with what the driver typed.
class PrecheckCheck {
  const PrecheckCheck({
    required this.field,
    required this.label,
    required this.status,
    required this.message,
    this.declared,
    this.read,
  });

  final String field;
  final String label;
  final PrecheckStatus status;
  final String message;
  final Object? declared;
  final Object? read;

  factory PrecheckCheck.fromJson(Map<String, dynamic> json) => PrecheckCheck(
    field: '${json['field'] ?? ''}',
    label: '${json['label'] ?? ''}',
    status: switch (json['status']) {
      'ok' => PrecheckStatus.ok,
      'different' => PrecheckStatus.different,
      _ => PrecheckStatus.unreadable,
    },
    message: '${json['message'] ?? ''}',
    declared: json['declared'],
    read: json['read'],
  );

  Map<String, dynamic> toJson() => {
    'field': field,
    'label': label,
    'status': switch (status) {
      PrecheckStatus.ok => 'ok',
      PrecheckStatus.different => 'different',
      PrecheckStatus.unreadable => 'illisible',
    },
    'message': message,
    'declared': declared,
    'read': read,
  };
}

/// What the AI read on the carte grise and how it compares with the
/// application. Advice only: an administrator always decides.
class RegistrationPrecheck {
  const RegistrationPrecheck({
    required this.verdict,
    required this.summary,
    required this.checks,
    required this.qualityIssues,
    required this.declared,
    required this.checkedAt,
    this.readPlate,
    this.readPtacKg,
    this.readEmptyWeightKg,
    this.readPayloadKg,
    this.vehicleCategory,
    this.notes = '',
    this.confidence,
  });

  final PrecheckVerdict verdict;
  final String summary;
  final List<PrecheckCheck> checks;
  final List<String> qualityIssues;

  /// The values the driver had typed when the check ran.
  final Map<String, dynamic> declared;
  final DateTime checkedAt;

  final String? readPlate;
  final int? readPtacKg;
  final int? readEmptyWeightKg;
  final int? readPayloadKg;
  final String? vehicleCategory;
  final String notes;
  final double? confidence;

  static const qualityLabels = {
    'floue': 'photo floue',
    'sombre': 'photo trop sombre',
    'reflet': 'reflet',
    'coupee': 'document coupé',
    'photocopie': 'photocopie',
    'ecran': 'photo d’un écran',
  };

  /// The values sent to the AI for this application.
  static Map<String, dynamic> declaredFor(
    VehicleType vehicle,
    double capacityKg,
    VehicleDetails details,
  ) => {
    'vehicle': vehicle.id,
    'plate': details.plate == null
        ? null
        : VehicleCompliance.normalizePlate(details.plate!),
    'ptac_kg': details.ptacKg,
    'empty_weight_kg': details.emptyWeightKg,
    'capacity_kg': capacityKg.round(),
    'driver_allowance_kg': VehicleCompliance.driverAllowanceKg,
  };

  /// False when the driver changed a value after the check: it must run
  /// again before its result means anything.
  bool matches(VehicleType vehicle, double capacityKg, VehicleDetails details) {
    final now = declaredFor(vehicle, capacityKg, details);
    return now.entries.every((e) => declared[e.key] == e.value);
  }

  List<PrecheckCheck> get problems =>
      checks.where((c) => c.status != PrecheckStatus.ok).toList();

  /// The PTAC or the empty weight read differs from the typed one.
  bool get weightsDiffer => checks.any(
    (c) =>
        (c.field == 'ptac' || c.field == 'empty_weight') &&
        c.status == PrecheckStatus.different &&
        c.read != null,
  );

  static int? _int(Object? v) => v is num && v > 0 ? v.round() : null;

  factory RegistrationPrecheck.fromJson(
    Map<String, dynamic> json, {
    required Map<String, dynamic> declared,
    DateTime? checkedAt,
  }) {
    final read = json['read'] is Map
        ? Map<String, dynamic>.from(json['read'] as Map)
        : const <String, dynamic>{};
    final checks = json['checks'] is List
        ? [
            for (final c in json['checks'] as List)
              if (c is Map)
                PrecheckCheck.fromJson(Map<String, dynamic>.from(c)),
          ]
        : <PrecheckCheck>[];
    final plate = '${read['plate'] ?? ''}'.trim();
    return RegistrationPrecheck(
      verdict: PrecheckVerdict.fromId(json['verdict']),
      summary: '${json['summary'] ?? ''}',
      checks: checks,
      qualityIssues: [
        if (json['quality_issues'] is List)
          for (final q in json['quality_issues'] as List) '$q',
      ],
      declared: Map<String, dynamic>.from(
        json['declared'] is Map ? json['declared'] as Map : declared,
      ),
      checkedAt: checkedAt ?? _date(json['checked_at']) ?? DateTime.now(),
      readPlate: plate.isEmpty ? null : plate,
      readPtacKg: _int(read['ptac_kg']),
      readEmptyWeightKg: _int(read['empty_weight_kg']),
      readPayloadKg: read['payload_kg'] is num
          ? (read['payload_kg'] as num).round()
          : null,
      vehicleCategory: read['vehicle_category'] as String?,
      notes: '${json['notes'] ?? ''}',
      confidence: (json['confidence'] as num?)?.toDouble(),
    );
  }

  static DateTime? _date(Object? v) {
    if (v is String) return DateTime.tryParse(v);
    if (v is DateTime) return v;
    try {
      return (v as dynamic)?.toDate() as DateTime?; // Firestore Timestamp
    } catch (_) {
      return null;
    }
  }

  /// Saved with the application in `drivers/{uid}.ai_precheck`.
  Map<String, dynamic> toJson() => {
    'verdict': verdict.id,
    'summary': summary,
    'checks': [for (final c in checks) c.toJson()],
    'quality_issues': qualityIssues,
    'declared': declared,
    'checked_at': checkedAt.toIso8601String(),
    'read': {
      'plate': readPlate,
      'ptac_kg': readPtacKg,
      'empty_weight_kg': readEmptyWeightKg,
      'payload_kg': readPayloadKg,
      'vehicle_category': vehicleCategory,
    },
    'notes': notes,
    'confidence': confidence,
  };
}
