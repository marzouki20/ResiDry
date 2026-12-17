import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../data/mission_repository.dart';
import '../../data/route_service.dart';
import '../../domain/mission_stops.dart';
import '../../models/mission.dart';
import 'navigation_page.dart';

/// Opens the GPS to a stop; replaced in tests.
typedef MissionNavigator = Future<void> Function(
  MissionStop stop, {
  String? arrivalActionLabel,
  Future<void> Function()? onArrivalAction,
});

/// What the driver can confirm when the GPS says they arrived at [stop].
(String, MissionStatus)? arrivalStep(Mission m, MissionStop stop) {
  if (stop.kind == StopKind.residence) {
    return m.status.index <= MissionStatus.enRoute.index
        ? ('Je suis arrivé au casier', MissionStatus.arrivee)
        : null;
  }
  if (m.type == MissionType.collecte && m.status == MissionStatus.arrivee) {
    return ('Linge déposé · terminer la mission', MissionStatus.terminee);
  }
  if (m.type == MissionType.livraison &&
      m.status.index <= MissionStatus.acceptee.index) {
    return ('Linge récupéré · partir vers la résidence', MissionStatus.enRoute);
  }
  return null;
}

/// Guides the driver to [stop] of [mission] and moves the mission on when
/// they confirm the arrival. Going to the locker of an accepted mission
/// starts it (en_route).
Future<void> navigateMission(
  BuildContext context, {
  required Mission mission,
  required MissionStop stop,
  required MissionRepository repository,
  required void Function(String message) onMessage,
  RouteProfile profile = RouteProfile.car,
  MissionNavigator? navigate,
}) async {
  if (!stop.canNavigate) {
    onMessage('Pas de position GPS pour ${stop.title}.');
    return;
  }
  var current = mission;
  if (stop.kind == StopKind.residence &&
      current.status == MissionStatus.acceptee) {
    try {
      await repository.updateStatus(current.id, MissionStatus.enRoute);
      current = current.copyWith(status: MissionStatus.enRoute);
      onMessage('Mission démarrée.');
    } catch (error) {
      onMessage('Impossible de démarrer la mission : $error');
      return;
    }
  }
  if (!context.mounted) return;
  final step = arrivalStep(current, stop);
  Future<void> confirm() async {
    final (_, status) = step!;
    // Moving forward from a step the driver may have skipped (accepted →
    // arrived) goes through the steps in between.
    var at = current.status;
    while (at != status && at.index < status.index) {
      final next = MissionStatus.values[at.index + 1];
      await repository.updateStatus(current.id, next);
      at = next;
    }
  }

  if (navigate != null) {
    await navigate(
      stop,
      arrivalActionLabel: step?.$1,
      onArrivalAction: step == null ? null : confirm,
    );
    return;
  }
  await NavigationPage.open(
    context,
    destination: LatLng(stop.latitude!, stop.longitude!),
    title: stop.title,
    address: stop.address,
    profile: profile,
    arrivalActionLabel: step?.$1,
    onArrivalAction: step == null ? null : confirm,
  );
}
