import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/service_zone.dart';
import '../../../domain/tunisia.dart';

/// OpenStreetMap tiles (free, no key). Respect the OSM tile policy: the
/// package name identifies the app; heavy production use needs a tile host.
TileLayer osmTileLayer() => TileLayer(
  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  userAgentPackageName: 'com.residry.app',
  maxZoom: 19,
);

/// Bounds that just contain the circle of the zone, for camera fitting.
LatLngBounds zoneBounds(LatLng center, double radiusKm) {
  final dLat = radiusKm / 111.32;
  final dLng = radiusKm / (111.32 * math.cos(center.latitude * math.pi / 180));
  return LatLngBounds(
    LatLng(center.latitude - dLat, center.longitude - dLng),
    LatLng(center.latitude + dLat, center.longitude + dLng),
  );
}

/// Greys out everything outside Tunisia and draws the national border,
/// so the driver only works with the Tunisian map.
PolygonLayer tunisiaMaskLayer() => PolygonLayer(
  polygons: [
    Polygon(
      points: const [
        LatLng(85, -180),
        LatLng(85, 180),
        LatLng(-85, 180),
        LatLng(-85, -180),
      ],
      holePointsList: const [Tunisia.outline],
      color: const Color(0xFF1B2A4A).withValues(alpha: 0.55),
      borderStrokeWidth: 0,
    ),
    Polygon(
      points: Tunisia.outline,
      color: Colors.transparent,
      borderColor: AppColors.navy,
      borderStrokeWidth: 2,
    ),
  ],
);

CircleLayer zoneCircleLayer(LatLng center, double radiusKm) => CircleLayer(
  circles: [
    CircleMarker(
      point: center,
      radius: radiusKm * 1000,
      useRadiusInMeter: true,
      color: AppColors.cyan.withValues(alpha: 0.16),
      borderColor: AppColors.cyan,
      borderStrokeWidth: 2,
    ),
  ],
);

/// Read-only map card that shows the chosen zone (used in steps 2 and 3).
class ZonePreviewMap extends StatelessWidget {
  const ZonePreviewMap({super.key, required this.zone, this.height = 180});

  final ServiceZone zone;
  final double height;

  @override
  Widget build(BuildContext context) {
    final center = LatLng(zone.latitude, zone.longitude);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: height,
        child: IgnorePointer(
          child: FlutterMap(
            // A new key rebuilds the camera when the zone changes.
            key: ValueKey(zone),
            options: MapOptions(
              initialCameraFit: CameraFit.bounds(
                bounds: zoneBounds(center, zone.radiusKm),
                padding: const EdgeInsets.all(18),
              ),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.none,
              ),
            ),
            children: [
              osmTileLayer(),
              tunisiaMaskLayer(),
              zoneCircleLayer(center, zone.radiusKm),
              MarkerLayer(
                markers: [
                  Marker(
                    point: center,
                    width: 40,
                    height: 40,
                    alignment: Alignment.topCenter,
                    child: const Icon(
                      Icons.location_on_rounded,
                      color: AppColors.coral,
                      size: 40,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
