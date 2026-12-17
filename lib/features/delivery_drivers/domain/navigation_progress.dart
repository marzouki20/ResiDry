import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../data/route_service.dart';

/// Where the driver is along a [NavRoute]: what is left, the next
/// maneuver, and whether they left the route or arrived.
class NavigationProgress {
  const NavigationProgress({
    required this.snapped,
    required this.offRouteM,
    required this.travelledM,
    required this.remainingM,
    required this.remainingS,
    required this.segmentIndex,
    required this.next,
    required this.afterNext,
    required this.toNextM,
    required this.arrived,
  });

  /// The driver's position moved onto the route line.
  final LatLng snapped;

  /// Distance between the driver and the route line, in meters.
  final double offRouteM;

  final double travelledM;
  final double remainingM;

  /// Remaining time, from the route's own speed.
  final double remainingS;

  /// Index of the route segment the driver is on (points[i] → points[i+1]).
  final int segmentIndex;

  /// Next maneuver and the one after it (for « Puis... »).
  final NavStep? next;
  final NavStep? afterNext;

  /// Distance to [next], in meters.
  final double toNextM;
  final bool arrived;

  /// Beyond this distance from the line, the route is computed again.
  static const offRouteLimitM = 50.0;

  /// Closer than this to the destination counts as arrived.
  static const arrivalRadiusM = 30.0;

  bool get isOffRoute => offRouteM > offRouteLimitM;

  /// Locates [position] on [route]. [fromSegment] is where the driver was
  /// last time: the search stays near it so a road passing twice close by
  /// does not make the progress jump back.
  static NavigationProgress locate(
    NavRoute route,
    LatLng position, {
    int fromSegment = 0,
  }) {
    final points = route.points;
    if (points.length < 2) {
      final d = points.isEmpty
          ? 0.0
          : _distance.as(LengthUnit.Meter, position, points.first);
      return NavigationProgress(
        snapped: points.isEmpty ? position : points.first,
        offRouteM: d,
        travelledM: 0,
        remainingM: d,
        remainingS: 0,
        segmentIndex: 0,
        next: route.steps.isEmpty ? null : route.steps.last,
        afterNext: null,
        toNextM: d,
        arrived: d <= arrivalRadiusM,
      );
    }

    // Distance along the line up to each point.
    final along = List<double>.filled(points.length, 0);
    for (var i = 1; i < points.length; i++) {
      along[i] =
          along[i - 1] +
          _distance.as(LengthUnit.Meter, points[i - 1], points[i]);
    }
    final total = along.last;

    var best = double.infinity;
    var bestIndex = 0;
    var bestT = 0.0;
    final start = math.max(0, math.min(fromSegment, points.length - 2) - 3);
    for (var i = start; i < points.length - 1; i++) {
      final (t, d) = _project(position, points[i], points[i + 1]);
      if (d < best) {
        best = d;
        bestIndex = i;
        bestT = t;
      }
    }

    final a = points[bestIndex];
    final b = points[bestIndex + 1];
    final snapped = LatLng(
      a.latitude + (b.latitude - a.latitude) * bestT,
      a.longitude + (b.longitude - a.longitude) * bestT,
    );
    final travelled =
        along[bestIndex] + (along[bestIndex + 1] - along[bestIndex]) * bestT;
    // OSRM's step lengths and the line can differ by a few meters; scale
    // the line distance to the steps so maneuvers line up.
    final stepsTotal = route.distanceM > 0 ? route.distanceM : total;
    final progressM = total > 0 ? travelled * stepsTotal / total : 0.0;
    final remaining = math.max(0.0, stepsTotal - progressM);

    // Next maneuver: the first one still ahead (a few meters of slack so
    // the instruction changes just after the turn, not before).
    NavStep? next;
    NavStep? afterNext;
    for (var i = 0; i < route.steps.length; i++) {
      final step = route.steps[i];
      if (step.type == 'depart') continue;
      if (step.startM > progressM + 5) {
        next = step;
        afterNext = i + 1 < route.steps.length ? route.steps[i + 1] : null;
        break;
      }
    }
    next ??= route.steps.isEmpty ? null : route.steps.last;
    final toNext = next == null
        ? remaining
        : math.max(0.0, next.startM - progressM);

    final toEnd = _distance.as(LengthUnit.Meter, position, points.last);
    return NavigationProgress(
      snapped: snapped,
      offRouteM: best,
      travelledM: progressM,
      remainingM: remaining,
      remainingS: route.distanceM > 0
          ? route.durationS * remaining / route.distanceM
          : 0,
      segmentIndex: bestIndex,
      next: next,
      afterNext: afterNext,
      toNextM: toNext,
      arrived:
          toEnd <= arrivalRadiusM ||
          (remaining <= arrivalRadiusM && best <= offRouteLimitM),
    );
  }

  /// Route line still ahead of the driver, starting at [snapped].
  static List<LatLng> remainingLine(NavRoute route, NavigationProgress p) => [
    p.snapped,
    ...route.points.skip(p.segmentIndex + 1),
  ];

  static const _distance = Distance();

  /// Projects [p] on segment [a]→[b] using a local flat approximation
  /// (fine over a few hundred meters). Returns the position on the
  /// segment (0..1) and the distance to it in meters.
  static (double, double) _project(LatLng p, LatLng a, LatLng b) {
    final cosLat = math.cos(p.latitude * math.pi / 180);
    const m = 111320.0;
    final ax = a.longitude * cosLat * m, ay = a.latitude * m;
    final bx = b.longitude * cosLat * m, by = b.latitude * m;
    final px = p.longitude * cosLat * m, py = p.latitude * m;
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    var t = len2 == 0 ? 0.0 : ((px - ax) * dx + (py - ay) * dy) / len2;
    t = t.clamp(0.0, 1.0);
    final qx = ax + dx * t, qy = ay + dy * t;
    return (t, math.sqrt((px - qx) * (px - qx) + (py - qy) * (py - qy)));
  }
}

/// « 350 m », « 1,2 km », « 12 km ».
String formatNavDistance(double meters) {
  if (meters < 1000) {
    final rounded = meters < 100
        ? (meters / 10).round() * 10
        : (meters / 50).round() * 50;
    return '${math.max(rounded, 0)} m';
  }
  final km = meters / 1000;
  return km < 10
      ? '${km.toStringAsFixed(1).replaceAll('.', ',')} km'
      : '${km.round()} km';
}

/// « 4 min », « 1 h 05 ».
String formatNavDuration(double seconds) {
  final minutes = (seconds / 60).ceil();
  if (minutes < 60) return '${math.max(minutes, 1)} min';
  return '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}';
}
