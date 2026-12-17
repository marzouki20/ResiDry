import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/driver_documents.dart';
import '../domain/driver_onboarding_draft.dart';
import '../domain/registration_precheck.dart';
import '../models/incident.dart';
import '../domain/mission_stops.dart';
import '../models/mission.dart';

/// Where the ResiDry AI (n8n workflow « ResiDry IA – livreurs ») is.
///
/// The address changes with each free Cloudflare tunnel, so it is set in
/// the hidden debug screen and kept on the phone. Both values can also be
/// given at build time: --dart-define=RESIDRY_AI_URL=... and
/// --dart-define=RESIDRY_AI_KEY=...
class AiConfig {
  const AiConfig({required this.url, required this.key});

  /// Base address, e.g. https://xxx.trycloudflare.com (no path).
  final String url;

  /// Shared secret checked by the workflow (header X-ResiDry-Key).
  final String key;

  bool get isSet => url.isNotEmpty && key.isNotEmpty;

  Uri get endpoint =>
      Uri.parse('${url.replaceAll(RegExp(r'/+$'), '')}/webhook/residry-ai');

  static const _urlPref = 'residry_ai_url';
  static const _keyPref = 'residry_ai_key';

  static Future<AiConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AiConfig(
      url:
          prefs.getString(_urlPref) ??
          const String.fromEnvironment('RESIDRY_AI_URL'),
      key:
          prefs.getString(_keyPref) ??
          const String.fromEnvironment('RESIDRY_AI_KEY'),
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_urlPref, url.trim());
    await prefs.setString(_keyPref, key.trim());
  }
}

/// The AI's reading of an incident report.
class IncidentAiAdvice {
  const IncidentAiAdvice({
    required this.type,
    required this.description,
    required this.severity,
    required this.actions,
    required this.photoSummary,
    required this.photoMatches,
    required this.confidence,
  });

  final IncidentType type;

  /// The driver's text, rewritten clearly.
  final String description;

  /// faible, moyenne, haute or critique.
  final String severity;

  /// What the driver can do right now.
  final List<String> actions;

  /// What the photo shows (empty without photo).
  final String photoSummary;

  /// False when the photo does not show the reported problem.
  final bool photoMatches;
  final double confidence;

  static const severities = ['faible', 'moyenne', 'haute', 'critique'];

  factory IncidentAiAdvice.fromJson(Map<String, dynamic> json) {
    final severity = json['severity'] as String? ?? 'moyenne';
    return IncidentAiAdvice(
      type: IncidentType.fromId(json['type']),
      description: (json['description'] as String? ?? '').trim(),
      severity: severities.contains(severity) ? severity : 'moyenne',
      actions: [
        for (final a in json['actions'] as List? ?? const [])
          if (a is String && a.trim().isNotEmpty) a.trim(),
      ],
      photoSummary: (json['photo_summary'] as String? ?? '').trim(),
      photoMatches: json['photo_matches'] != false,
      confidence: ((json['confidence'] as num?) ?? 0).toDouble().clamp(0, 1),
    );
  }

  /// Saved with the incident (field `ai`) for the administrators.
  Map<String, dynamic> toMap({required bool applied}) => {
    'suggested_type': type.id,
    'suggested_description': description,
    'severity': severity,
    'actions': actions,
    'photo_summary': photoSummary,
    'photo_matches': photoMatches,
    'confidence': confidence,
    'applied': applied,
  };
}

/// One stop of an optimized tour.
class TourStopPlan {
  const TourStopPlan({
    required this.missionId,
    required this.rank,
    required this.eta,
    required this.lateMin,
    required this.waitMin,
    required this.legKm,
    required this.legMin,
    this.tip,
  });

  final String missionId;
  final int rank;

  /// Planned arrival, « HH:mm ».
  final String eta;
  final int lateMin;
  final int waitMin;
  final double legKm;
  final int legMin;

  /// Gemini's advice for this stop.
  final String? tip;
}

/// The day's tour in the best order (computed in n8n from real road
/// times, time windows and priorities), explained by Gemini.
class TourPlan {
  const TourPlan({
    required this.order,
    required this.stops,
    required this.totalKm,
    required this.driveMin,
    required this.end,
    required this.lateCount,
    required this.usualOrder,
    required this.usualEnd,
    required this.usualKm,
    required this.usualLateCount,
    required this.gainMin,
    required this.gainKm,
    required this.fromRoads,
    required this.summary,
    required this.explained,
    required this.createdAt,
  });

  /// Mission ids in the order to follow.
  final List<String> order;
  final Map<String, TourStopPlan> stops;
  final double totalKm;
  final int driveMin;
  final String end;
  final int lateCount;

  /// The same missions by time window, for comparison.
  final List<String> usualOrder;
  final String usualEnd;
  final double usualKm;
  final int usualLateCount;
  final int gainMin;
  final double gainKm;

  /// Real road times (OSRM); false: straight-line estimate.
  final bool fromRoads;
  final String summary;

  /// False when Gemini did not answer (the order is still optimized).
  final bool explained;
  final DateTime createdAt;

  factory TourPlan.fromJson(Map<String, dynamic> json, {DateTime? at}) {
    final tips = <String, String>{
      for (final t in json['tips'] as List? ?? const [])
        if (t is Map && t['id'] is String && t['tip'] is String)
          t['id'] as String: (t['tip'] as String).trim(),
    };
    final usual = json['usual'] is Map
        ? Map<String, dynamic>.from(json['usual'] as Map)
        : const <String, dynamic>{};
    double d(Object? v) => (v as num?)?.toDouble() ?? 0;
    int i(Object? v) => (v as num?)?.round() ?? 0;
    return TourPlan(
      order: [for (final id in json['order'] as List? ?? const []) '$id'],
      stops: {
        for (final raw in json['stops'] as List? ?? const [])
          if (raw is Map)
            '${raw['id']}': TourStopPlan(
              missionId: '${raw['id']}',
              rank: i(raw['rank']),
              eta: '${raw['eta'] ?? ''}',
              lateMin: i(raw['late_min']),
              waitMin: i(raw['wait_min']),
              legKm: d(raw['leg_km']),
              legMin: i(raw['leg_min']),
              tip: tips['${raw['id']}'],
            ),
      },
      totalKm: d(json['total_km']),
      driveMin: i(json['drive_min']),
      end: '${json['end'] ?? ''}',
      lateCount: i(json['late_count']),
      usualOrder: [for (final id in usual['order'] as List? ?? const []) '$id'],
      usualEnd: '${usual['end'] ?? ''}',
      usualKm: d(usual['total_km']),
      usualLateCount: i(usual['late_count']),
      gainMin: i(json['gain_min']),
      gainKm: d(json['gain_km']),
      fromRoads: json['source'] == 'osrm',
      summary: (json['summary'] as String? ?? '').trim(),
      explained: json['explained'] == true,
      createdAt: at ?? DateTime.now(),
    );
  }

  /// True when the order differs from the usual one (by time window).
  bool get changesOrder => order.join() != usualOrder.join();
}

class AiUnavailableException implements Exception {
  const AiUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Calls the ResiDry AI through n8n, which asks Google Gemini.
///
/// Only what the AI needs is sent: the mission type, the problem and a
/// reduced photo; never the resident's name. For the driver's papers,
/// only the carte grise is sent, never the CIN, the licence or the selfie.
class AiAssistantService {
  AiAssistantService({http.Client? client, Future<AiConfig> Function()? config})
    : _client = client ?? http.Client(),
      _config = config ?? AiConfig.load;

  final http.Client _client;
  final Future<AiConfig> Function() _config;

  /// Checks that n8n and Gemini answer.
  Future<void> ping() async {
    final result = await _call({'task': 'ping'});
    if (result['ok'] != true) {
      throw const AiUnavailableException('Réponse inattendue de l’IA.');
    }
  }

  Future<IncidentAiAdvice> analyzeIncident({
    required String description,
    required MissionType missionType,
    IncidentType? hint,
    File? photo,
  }) async {
    String? photoBase64;
    if (photo != null) {
      final bytes = await photo.readAsBytes();
      final small = await compute(shrinkForAi, bytes);
      photoBase64 = base64Encode(small);
    }
    final result = await _call({
      'task': 'incident',
      'description': description.trim(),
      'mission_type': missionType.id,
      'type_hint': hint?.id,
      'has_photo': photoBase64 != null,
      'photo_base64': ?photoBase64,
    });
    return IncidentAiAdvice.fromJson(result);
  }

  /// Asks n8n for the best order of [missions] from the driver's
  /// position. Only places, time windows and priorities are sent: no
  /// resident names.
  Future<TourPlan> planTour({
    required double latitude,
    required double longitude,
    required List<Mission> missions,
    required DateTime now,
    bool bike = false,
  }) async {
    String hm(DateTime t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final stops = [
      for (final m in missions)
        if (m.currentStop case final stop? when stop.canNavigate)
          {
            'id': m.id,
            'kind': m.type.id,
            'step': stop.kind == StopKind.laundry ? 'laundry' : 'residence',
            'place': stop.title,
            'priority': m.priority.id,
            'start': hm(m.timeWindowStart),
            'end': hm(m.timeWindowEnd),
            'lat': stop.latitude,
            'lng': stop.longitude,
          },
    ];
    if (stops.isEmpty) {
      throw const AiUnavailableException(
        'Aucune mission à venir avec une position à organiser.',
      );
    }
    final result = await _call({
      'task': 'tour',
      'profile': bike ? 'bike' : 'car',
      'now': hm(now),
      'start': {'lat': latitude, 'lng': longitude},
      'stops': stops,
    });
    return TourPlan.fromJson(result, at: now);
  }

  /// Asks the AI to read the carte grise and compare it with what the
  /// driver typed. Only the carte grise photos are sent (never the CIN,
  /// the licence or the selfie).
  Future<RegistrationPrecheck> precheckRegistration({
    required List<Uint8List> photos,
    required VehicleType vehicle,
    required double capacityKg,
    required VehicleDetails details,
    DateTime? now,
  }) async {
    if (photos.isEmpty) {
      throw const AiUnavailableException(
        'Ajoutez d’abord la photo de la carte grise.',
      );
    }
    final declared = RegistrationPrecheck.declaredFor(
      vehicle,
      capacityKg,
      details,
    );
    final encoded = <String>[
      for (final bytes in photos.take(2))
        base64Encode(await compute(shrinkDocumentForAi, bytes)),
    ];
    final result = await _call({
      'task': 'documents',
      'photos': encoded,
      'declared': declared,
    }, timeout: const Duration(seconds: 75));
    return RegistrationPrecheck.fromJson(
      result,
      declared: declared,
      checkedAt: now ?? DateTime.now(),
    );
  }

  Future<Map<String, dynamic>> _call(
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final config = await _config();
    if (!config.isSet) {
      throw const AiUnavailableException(
        'IA non configurée : renseignez l’adresse du serveur n8n dans '
        'l’écran de debug.',
      );
    }
    final http.Response response;
    try {
      response = await _client
          .post(
            config.endpoint,
            headers: {
              'Content-Type': 'application/json',
              'X-ResiDry-Key': config.key,
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const AiUnavailableException('L’IA met trop de temps à répondre.');
    } catch (_) {
      throw const AiUnavailableException(
        'Serveur IA injoignable (n8n arrêté ou tunnel fermé).',
      );
    }
    if (response.statusCode == 401) {
      throw const AiUnavailableException('Clé du serveur IA refusée.');
    }
    if (response.statusCode == 404) {
      throw const AiUnavailableException(
        'Workflow IA introuvable : vérifiez qu’il est publié dans n8n.',
      );
    }
    Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      json = null;
    }
    if (json is! Map<String, dynamic>) {
      throw AiUnavailableException(
        'Serveur IA indisponible (erreur ${response.statusCode}).',
      );
    }
    if (json['ok'] != true) {
      throw AiUnavailableException(
        'L’IA n’a pas pu répondre : ${json['error'] ?? 'erreur inconnue'}',
      );
    }
    final result = json['result'];
    if (result is! Map<String, dynamic>) {
      throw const AiUnavailableException('Réponse de l’IA incomplète.');
    }
    return result;
  }
}

/// Reduces a photo to 1024 px and JPEG 75 % (~100–200 KB) so it travels
/// fast; run with [compute].
Uint8List shrinkForAi(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return bytes;
  final resized = image.width >= image.height
      ? (image.width > 1024 ? img.copyResize(image, width: 1024) : image)
      : (image.height > 1024 ? img.copyResize(image, height: 1024) : image);
  return Uint8List.fromList(img.encodeJpg(resized, quality: 75));
}

/// Document photos keep more detail than incident photos so the small
/// text of the carte grise stays readable: 1600 px, JPEG 85 %.
Uint8List shrinkDocumentForAi(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return bytes;
  final resized = image.width >= image.height
      ? (image.width > 1600 ? img.copyResize(image, width: 1600) : image)
      : (image.height > 1600 ? img.copyResize(image, height: 1600) : image);
  return Uint8List.fromList(img.encodeJpg(resized, quality: 85));
}
