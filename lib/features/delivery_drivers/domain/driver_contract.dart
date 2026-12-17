import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'driver_documents.dart';
import 'driver_onboarding_draft.dart';
import 'service_zone.dart';

/// One article of the contract.
class ContractArticle {
  const ContractArticle(this.title, this.body);

  final String title;
  final String body;
}

/// The service contract between ResiDry and an approved driver, already
/// filled with what the driver sent and the administrator approved. The
/// driver only reads it and signs it in the app.
///
/// The wording is a model for the project: it must be checked by a lawyer
/// before real use.
class DriverContract {
  const DriverContract({
    required this.number,
    required this.issuedAt,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.vehicle,
    required this.capacityKg,
    required this.plate,
    required this.payloadKg,
    required this.zone,
    required this.insuranceExpiry,
  });

  static const version = '2026-12-v1';
  static const company = 'ResiDry';

  final String number;
  final DateTime issuedAt;
  final String fullName;
  final String? email;
  final String? phone;
  final VehicleType? vehicle;
  final double? capacityKg;
  final String? plate;
  final int? payloadKg;
  final ServiceZone? zone;
  final DateTime? insuranceExpiry;

  /// Contract number from the driver's id, the same on every device.
  static String numberFor(String uid, DateTime issuedAt) =>
      'RD-${issuedAt.year}-${uid.substring(0, uid.length < 6 ? uid.length : 6).toUpperCase()}';

  /// Builds the contract from the `drivers/{uid}` document and the phone
  /// saved at sign-up in `users/{uid}`.
  factory DriverContract.fromDriverDoc(
    String uid,
    Map<String, dynamic> data, {
    String? phone,
    required DateTime now,
  }) {
    final contract = data['contract'];
    final issued = contract is Map && contract['issued_at'] is String
        ? DateTime.tryParse(contract['issued_at'] as String) ?? now
        : now;
    final details = VehicleDetails.fromJson(data['vehicle_details']);
    final compliance = data['compliance'];
    final zoneRaw = data['service_zone'];
    return DriverContract(
      number: contract is Map && contract['number'] is String
          ? contract['number'] as String
          : numberFor(uid, issued),
      issuedAt: issued,
      fullName: (data['full_name'] as String?)?.trim().isNotEmpty == true
          ? (data['full_name'] as String).trim()
          : 'Livreur',
      email: data['email'] as String?,
      phone: phone,
      vehicle: VehicleType.fromId(data['vehicle_type'] as String?),
      capacityKg: (data['capacity_kg'] as num?)?.toDouble(),
      plate: details.plate,
      payloadKg: compliance is Map
          ? (compliance['payload_kg'] as num?)?.round()
          : null,
      zone: ServiceZone.fromMap(zoneRaw),
      insuranceExpiry: details.insuranceExpiry,
    );
  }

  static String date(DateTime? d) => d == null
      ? '—'
      : '${d.day.toString().padLeft(2, '0')}/'
            '${d.month.toString().padLeft(2, '0')}/${d.year}';

  String get _vehicleText {
    final v = vehicle;
    if (v == null) return 'le véhicule déclaré';
    final parts = [
      v.label.toLowerCase(),
      if (plate != null && plate!.isNotEmpty) 'immatriculé $plate',
    ];
    return parts.join(' ');
  }

  String get _capacityText {
    final declared = capacityKg == null
        ? 'la charge déclarée'
        : '${capacityKg!.toStringAsFixed(0)} kg';
    return payloadKg == null
        ? declared
        : '$declared (charge autorisée par la carte grise : $payloadKg kg)';
  }

  String get _zoneText {
    final z = zone;
    if (z == null) return 'la zone validée par ResiDry';
    return '${z.label}, dans un rayon de ${z.radiusKm.toStringAsFixed(z.radiusKm % 1 == 0 ? 0 : 1)} km';
  }

  List<ContractArticle> get articles => [
    ContractArticle(
      'Article 1 — Objet',
      'Le présent contrat définit les conditions dans lesquelles $fullName '
          '(« le Livreur ») réalise, pour $company, la collecte du linge sale '
          'dans les casiers connectés des résidences, son dépôt auprès des '
          'sociétés de lavage partenaires, puis la livraison du linge propre '
          'dans les casiers des résidents.',
    ),
    const ContractArticle(
      'Article 2 — Statut du Livreur',
      'Le Livreur exerce en tant que prestataire indépendant. Il reste libre '
          'de se connecter « En service » quand il le souhaite et d’accepter '
          'ou de refuser les missions proposées. Il est responsable de ses '
          'obligations fiscales et sociales.',
    ),
    ContractArticle(
      'Article 3 — Véhicule et charge',
      'Le Livreur utilise $_vehicleText. Il ne transporte jamais plus de '
          '$_capacityText. Toute modification du véhicule ou de la charge '
          'doit être déclarée et validée dans l’application avant utilisation.',
    ),
    ContractArticle(
      'Article 4 — Zone de service',
      'Les missions sont proposées dans la zone suivante : $_zoneText. '
          'Un changement de zone est demandé dans l’application et ne '
          's’applique qu’après validation par un administrateur ResiDry.',
    ),
    const ContractArticle(
      'Article 5 — Exécution des missions',
      'Le Livreur respecte les créneaux horaires, met à jour le statut de '
          'chaque mission (acceptée, en route, arrivée, terminée) et signale '
          'sans délai tout incident (casier bloqué, résident absent, linge '
          'endommagé, panne) avec une photo lorsque c’est possible.',
    ),
    const ContractArticle(
      'Article 6 — Soin du linge et confidentialité',
      'Le Livreur manipule le linge avec soin, ne l’ouvre pas et ne le '
          'confie à aucun tiers. Les codes d’ouverture des casiers, les '
          'adresses et les informations des résidents sont strictement '
          'confidentiels, pendant et après le contrat.',
    ),
    ContractArticle(
      'Article 7 — Documents et assurance',
      'Le Livreur maintient valides son permis, la carte grise et '
          'l’assurance du véhicule (échéance déclarée : '
          '${date(insuranceExpiry)}). Il transmet les nouveaux documents dans '
          'l’application avant leur expiration. À défaut, son compte est '
          'suspendu jusqu’à régularisation.',
    ),
    const ContractArticle(
      'Article 8 — Rémunération',
      'Chaque mission terminée est rémunérée selon le barème affiché dans '
          'l’application au moment de son acceptation. Le relevé des missions '
          'et des montants est consultable à tout moment dans l’application.',
    ),
    const ContractArticle(
      'Article 9 — Géolocalisation et données personnelles',
      'La position du Livreur n’est collectée que lorsqu’il est « En '
          'service », pour attribuer et suivre les missions. Ses données sont '
          'traitées conformément à la loi organique n° 2004-63 portant sur la '
          'protection des données à caractère personnel. Il dispose d’un droit '
          'd’accès et de rectification auprès de ResiDry.',
    ),
    const ContractArticle(
      'Article 10 — Durée et résiliation',
      'Le contrat est conclu pour une durée indéterminée. Chaque partie peut '
          'y mettre fin dans l’application avec un préavis de 7 jours. ResiDry '
          'peut suspendre le compte sans préavis en cas de fraude, de faux '
          'documents ou de manquement grave à la sécurité du linge.',
    ),
    const ContractArticle(
      'Article 11 — Signature électronique',
      'Le Livreur signe ce contrat dans l’application. Conformément à la loi '
          'n° 2000-83 relative aux échanges et au commerce électroniques, '
          'cette signature a la même valeur qu’une signature manuscrite. Le '
          'texte signé, la date et l’empreinte du document sont conservés.',
    ),
    const ContractArticle(
      'Article 12 — Litiges',
      'Le contrat est soumis au droit tunisien. À défaut d’accord amiable, '
          'les tribunaux de Tunis sont compétents.',
    ),
  ];

  /// The parties and the filled-in information, as shown at the top.
  Map<String, String> get summary => {
    'Contrat n°': number,
    'Établi le': date(issuedAt),
    'Livreur': fullName,
    'E-mail': ?email,
    'Téléphone': ?phone,
    'Véhicule': vehicle == null
        ? '—'
        : '${vehicle!.label}${plate == null ? '' : ' · $plate'}',
    'Charge': capacityKg == null
        ? '—'
        : '${capacityKg!.toStringAsFixed(0)} kg'
              '${payloadKg == null ? '' : ' (max. carte grise $payloadKg kg)'}',
    'Zone': zone?.label ?? '—',
  };

  /// The full text that is signed and kept.
  String get text {
    final buffer = StringBuffer()
      ..writeln('CONTRAT DE PRESTATION DE SERVICES — LIVREUR $company')
      ..writeln('Version $version');
    summary.forEach((k, v) => buffer.writeln('$k : $v'));
    for (final a in articles) {
      buffer
        ..writeln()
        ..writeln(a.title)
        ..writeln(a.body);
    }
    return buffer.toString();
  }

  /// SHA-256 of [text]: proves later that the signed text was not changed.
  String get fingerprint => sha256.convert(utf8.encode(text)).toString();
}

/// Where the contract of a driver stands.
enum ContractStatus {
  none,
  toSign,
  signed;

  static ContractStatus fromDriverDoc(Map<String, dynamic>? data) {
    final c = data?['contract'];
    if (c is! Map) return none;
    return switch (c['status']) {
      'signed' => signed,
      'to_sign' => toSign,
      _ => none,
    };
  }
}
