import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Road network used for the route.
enum RouteProfile {
  car('routed-car', 'en voiture'),
  bike('routed-bike', 'à vélo');

  const RouteProfile(this.server, this.label);

  /// Server of routing.openstreetmap.de for this profile.
  final String server;
  final String label;

  /// Bikes use cycle paths; motorbikes, cars and vans use roads.
  static RouteProfile forVehicle(String? vehicleId) =>
      vehicleId == 'bike' ? bike : car;
}

/// One maneuver of the route: where it is, what to do, on which street.
class NavStep {
  const NavStep({
    required this.location,
    required this.type,
    required this.modifier,
    required this.name,
    required this.distanceM,
    required this.startM,
    this.exit,
  });

  final LatLng location;

  /// OSRM maneuver type: depart, turn, roundabout, arrive...
  final String type;

  /// left, right, slight left, straight, uturn... (may be empty).
  final String modifier;

  /// Street taken after the maneuver (may be empty).
  final String name;

  /// Length of the stretch after the maneuver, in meters.
  final double distanceM;

  /// Distance from the start of the route to the maneuver, in meters.
  final double startM;

  /// Exit number on a roundabout.
  final int? exit;

  bool get isArrival => type == 'arrive';

  /// Instruction in French, e.g. « Tournez à droite sur Rue de Marseille ».
  String get instruction {
    final on = name.isEmpty ? '' : ' sur $name';
    final side = _side(modifier);
    switch (type) {
      case 'depart':
        return name.isEmpty ? 'Démarrez' : 'Démarrez sur $name';
      case 'arrive':
        return switch (modifier) {
          'left' ||
          'slight left' ||
          'sharp left' => 'Vous êtes arrivé, à gauche',
          'right' ||
          'slight right' ||
          'sharp right' => 'Vous êtes arrivé, à droite',
          _ => 'Vous êtes arrivé',
        };
      case 'roundabout':
      case 'rotary':
      case 'exit roundabout':
      case 'exit rotary':
        final n = exit;
        return n == null
            ? 'Au rond-point, continuez$on'
            : 'Au rond-point, prenez la ${n == 1 ? '1re' : '${n}e'} '
                  'sortie$on';
      case 'roundabout turn':
        return 'Au rond-point, tournez $side$on';
      case 'merge':
        return 'Insérez-vous$on';
      case 'on ramp':
        return 'Prenez la bretelle$on';
      case 'off ramp':
        return 'Prenez la sortie$on';
      case 'fork':
        return 'À l’embranchement, restez $side$on';
      case 'end of road':
        return 'Au bout de la route, tournez $side$on';
      case 'new name':
      case 'continue':
        if (modifier == 'uturn') return 'Faites demi-tour$on';
        if (modifier.isEmpty || modifier == 'straight') {
          return name.isEmpty ? 'Continuez tout droit' : 'Continuez sur $name';
        }
        return 'Tournez $side$on';
      default: // turn, notification...
        return switch (modifier) {
          'straight' || '' => 'Continuez tout droit$on',
          'uturn' => 'Faites demi-tour$on',
          'slight left' => 'Serrez à gauche$on',
          'slight right' => 'Serrez à droite$on',
          'sharp left' => 'Tournez franchement à gauche$on',
          'sharp right' => 'Tournez franchement à droite$on',
          _ => 'Tournez $side$on',
        };
    }
  }

  IconData get icon {
    switch (type) {
      case 'arrive':
        return Icons.flag_rounded;
      case 'depart':
        return Icons.navigation_rounded;
      case 'roundabout':
      case 'rotary':
      case 'roundabout turn':
      case 'exit roundabout':
      case 'exit rotary':
        return Icons.roundabout_right_rounded;
      case 'fork':
        return modifier.contains('left')
            ? Icons.fork_left_rounded
            : Icons.fork_right_rounded;
      case 'merge':
        return Icons.merge_rounded;
      case 'on ramp':
      case 'off ramp':
        return modifier.contains('left')
            ? Icons.ramp_left_rounded
            : Icons.ramp_right_rounded;
    }
    return switch (modifier) {
      'left' => Icons.turn_left_rounded,
      'right' => Icons.turn_right_rounded,
      'slight left' => Icons.turn_slight_left_rounded,
      'slight right' => Icons.turn_slight_right_rounded,
      'sharp left' => Icons.turn_sharp_left_rounded,
      'sharp right' => Icons.turn_sharp_right_rounded,
      'uturn' => Icons.u_turn_left_rounded,
      _ => Icons.straight_rounded,
    };
  }

  static String _side(String modifier) =>
      modifier.contains('left') ? 'à gauche' : 'à droite';
}

/// A computed route: the line to draw, its length and time, and the
/// maneuvers in order.
class NavRoute {
  const NavRoute({
    required this.points,
    required this.distanceM,
    required this.durationS,
    required this.steps,
  });

  final List<LatLng> points;
  final double distanceM;
  final double durationS;
  final List<NavStep> steps;

  /// Parses an OSRM `route` response (geometries=geojson, steps=true).
  factory NavRoute.fromOsrm(Map<String, dynamic> body) {
    final routes = body['routes'];
    if (body['code'] != 'Ok' || routes is! List || routes.isEmpty) {
      throw RouteException(
        body['code'] == 'NoRoute'
            ? 'Aucune route trouvée vers cette adresse.'
            : 'Itinéraire indisponible (${body['code'] ?? 'réponse vide'}).',
      );
    }
    final route = routes.first as Map<String, dynamic>;
    final coords = (route['geometry'] as Map)['coordinates'] as List;
    final steps = <NavStep>[];
    var start = 0.0;
    for (final leg in route['legs'] as List) {
      for (final raw in (leg as Map)['steps'] as List) {
        final step = raw as Map;
        final maneuver = step['maneuver'] as Map;
        final location = maneuver['location'] as List;
        final distance = (step['distance'] as num).toDouble();
        steps.add(
          NavStep(
            location: LatLng(
              (location[1] as num).toDouble(),
              (location[0] as num).toDouble(),
            ),
            type: maneuver['type'] as String? ?? 'turn',
            modifier: maneuver['modifier'] as String? ?? '',
            name: (step['name'] as String? ?? '').trim(),
            distanceM: distance,
            startM: start,
            exit: (maneuver['exit'] as num?)?.toInt(),
          ),
        );
        start += distance;
      }
    }
    return NavRoute(
      points: [
        for (final c in coords)
          LatLng(((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()),
      ],
      distanceM: (route['distance'] as num).toDouble(),
      durationS: (route['duration'] as num).toDouble(),
      steps: steps,
    );
  }
}

class RouteException implements Exception {
  const RouteException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Free turn-by-turn routes from OpenStreetMap data, computed by OSRM on
/// the FOSSGIS servers (routing.openstreetmap.de, no API key).
///
/// Their usage policy allows light use with an identifying User-Agent;
/// for production traffic, point [host] at a paid or self-hosted OSRM.
class RouteService {
  RouteService({http.Client? client, this.host = 'routing.openstreetmap.de'})
    : _client = client ?? http.Client();

  final http.Client _client;
  final String host;

  Future<NavRoute> route(
    LatLng from,
    LatLng to, {
    RouteProfile profile = RouteProfile.car,
  }) async {
    final path =
        '/${profile.server}/route/v1/driving/'
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}';
    final uri = Uri.https(host, path, {
      'overview': 'full',
      'geometries': 'geojson',
      'steps': 'true',
    });
    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: const {'User-Agent': 'ResiDry/1.0 (com.residry.app)'},
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const RouteException(
        'Le serveur d’itinéraire ne répond pas. Vérifiez votre connexion.',
      );
    } catch (_) {
      throw const RouteException(
        'Pas de connexion Internet pour calculer l’itinéraire.',
      );
    }
    if (response.statusCode == 429) {
      throw const RouteException(
        'Trop de demandes d’itinéraire, réessayez dans un instant.',
      );
    }
    final Object? body;
    try {
      body = jsonDecode(response.body);
    } on FormatException {
      throw RouteException(
        'Itinéraire indisponible (erreur ${response.statusCode}).',
      );
    }
    if (body is! Map<String, dynamic>) {
      throw const RouteException('Itinéraire indisponible.');
    }
    return NavRoute.fromOsrm(body);
  }
}
