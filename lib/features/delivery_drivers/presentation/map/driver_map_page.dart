import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/ai_assistant_service.dart';
import '../../data/driver_tracking_service.dart';
import '../../data/mission_repository.dart';
import '../../data/route_service.dart';
import '../../data/tour_plan_store.dart';
import '../../domain/mission_stops.dart';
import '../../domain/service_zone.dart';
import '../../models/mission.dart';
import '../missions/mission_detail_page.dart';
import '../missions/mission_ui.dart';
import '../navigation/mission_navigation.dart';
import '../navigation/navigation_page.dart' show navBlue;
import '../onboarding/widgets/zone_map.dart';

const _aiPurple = Color(0xFF7457E8);

/// Average urban speed used for the « ~x min » estimate (km/h).
const _estimateSpeedKmh = 22.0;

/// Road distance is longer than a straight line (~1.3× in town).
const _roadFactor = 1.3;

/// The day's route: today's missions in time order, joined by a line;
/// the remaining part starts from the driver's live position.
class DriverMapPage extends StatefulWidget {
  const DriverMapPage({
    super.key,
    required this.uid,
    required this.missions,
    required this.tracking,
    this.onOpenLocker,
    this.ai,
    this.navigate,
    this.firestore,
    this.clock = DateTime.now,
  });

  final String uid;
  final MissionRepository missions;
  final DriverTrackingService tracking;
  final ValueChanged<String>? onOpenLocker;

  /// Null: the ResiDry AI through n8n.
  final AiAssistantService? ai;

  /// Opens the GPS; replaced in tests.
  final MissionNavigator? navigate;

  /// Null: the app's Firestore (last known location when off duty).
  final FirebaseFirestore? firestore;
  final DateTime Function() clock;

  @override
  State<DriverMapPage> createState() => _DriverMapPageState();
}

class _DriverMapPageState extends State<DriverMapPage> {
  final _map = MapController();
  late final Stream<List<Mission>> _today = widget.missions
      .streamMissionsForDriver(widget.uid, widget.clock());
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _lastKnownSub;
  LatLng? _lastKnown;
  bool _fitted = false;
  Timer? _ticker;

  late final AiAssistantService _ai = widget.ai ?? AiAssistantService();
  final _store = TourPlanStore.instance;
  bool _planning = false;
  bool _bike = false;

  TourPlan? get _plan => _store.planFor(widget.uid, widget.clock());

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _optimize(List<Mission> missions) async {
    final driver = _driver;
    if (driver == null) {
      _snack('Position inconnue : passez « En service » pour optimiser.');
      return;
    }
    final open = missions.where((m) => !m.status.isFinal).toList();
    setState(() => _planning = true);
    try {
      final plan = await _ai.planTour(
        latitude: driver.latitude,
        longitude: driver.longitude,
        missions: open,
        now: widget.clock(),
        bike: _bike,
      );
      _store.save(widget.uid, plan);
      // The card shows « Ordre optimisé par l'IA »: no snack bar, it
      // would cover the GPS button.
      _fitted = false;
    } on AiUnavailableException catch (error) {
      _snack(error.message);
    } finally {
      if (mounted) setState(() => _planning = false);
    }
  }

  void _clearPlan() {
    _store.clear();
    setState(() => _fitted = false);
  }

  Future<void> _navigateTo(Mission mission) async {
    final stop = mission.currentStop;
    if (stop == null) return;
    await navigateMission(
      context,
      mission: mission,
      stop: stop,
      repository: widget.missions,
      profile: _bike ? RouteProfile.bike : RouteProfile.car,
      navigate: widget.navigate,
      onMessage: _snack,
    );
  }

  @override
  void initState() {
    super.initState();
    widget.tracking.addListener(_onTracking);
    _store.listenable.addListener(_onTracking);
    // Last position saved in Firestore, shown while off duty.
    _lastKnownSub = (widget.firestore ?? FirebaseFirestore.instance)
        .collection('drivers')
        .doc(widget.uid)
        .snapshots()
        .listen((doc) {
          _bike = doc.data()?['vehicle_type'] == 'bike';
          final geo = (doc.data()?['location'] as Map?)?['geopoint'];
          if (geo is GeoPoint && mounted) {
            setState(() => _lastKnown = LatLng(geo.latitude, geo.longitude));
          }
        }, onError: (_) {});
    // Refreshes « dernier envoi il y a x s ».
    _ticker = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && widget.tracking.isOn) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.tracking.removeListener(_onTracking);
    _store.listenable.removeListener(_onTracking);
    _lastKnownSub?.cancel();
    _ticker?.cancel();
    _map.dispose();
    super.dispose();
  }

  void _onTracking() {
    if (mounted) setState(() {});
  }

  LatLng? get _driver {
    final live = widget.tracking.lastPosition;
    if (live != null) return LatLng(live.latitude, live.longitude);
    return _lastKnown;
  }

  void _fit(List<LatLng> points) {
    if (points.isEmpty) return;
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        padding: const EdgeInsets.fromLTRB(48, 120, 48, 230),
        maxZoom: 16,
      ),
    );
  }

  void _centerOnDriver() {
    final driver = _driver;
    if (driver == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Position inconnue : passez « En service ».'),
        ),
      );
      return;
    }
    _map.move(driver, 16);
  }

  void _open(Mission mission) => MissionDetailPage.open(
    context,
    missionId: mission.id,
    repository: widget.missions,
    onOpenLocker: widget.onOpenLocker,
  );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Mission>>(
      stream: _today,
      builder: (context, snapshot) {
        final all = snapshot.data ?? const <Mission>[];
        final plan = _plan;
        final route = MapRoute.build(all, _driver, order: plan?.order);
        final points = [?_driver, for (final stop in route.stops) stop.point];
        if (!_fitted && snapshot.hasData && points.isNotEmpty) {
          _fitted = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fit(points);
          });
        }

        return Stack(
          children: [
            Positioned.fill(
              child: FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: points.isEmpty
                      ? const LatLng(36.8065, 10.1815)
                      : points.first,
                  initialZoom: 13,
                  minZoom: 6,
                  maxZoom: 18,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                ),
                children: [
                  osmTileLayer(),
                  PolylineLayer(
                    polylines: [
                      // Whole day, in order (light).
                      if (route.dayLine.length > 1)
                        Polyline(
                          points: route.dayLine,
                          strokeWidth: 4,
                          color: AppColors.navy.withValues(alpha: 0.25),
                        ),
                      // What is left from where the driver is (strong).
                      if (route.remainingLine.length > 1)
                        Polyline(
                          points: route.remainingLine,
                          strokeWidth: 5,
                          color: plan == null ? AppColors.cyan : _aiPurple,
                          borderStrokeWidth: 1.5,
                          borderColor: Colors.white,
                        ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      for (final stop in route.stops)
                        Marker(
                          point: stop.point,
                          width: 40,
                          height: 40,
                          child: _StopMarker(
                            stop: stop,
                            onTap: () => _open(stop.mission),
                          ),
                        ),
                      if (_driver != null)
                        Marker(
                          point: _driver!,
                          width: 34,
                          height: 34,
                          child: _DriverMarker(
                            live: widget.tracking.isOn,
                            heading: widget.tracking.lastPosition?.heading,
                          ),
                        ),
                    ],
                  ),
                  const RichAttributionWidget(
                    attributions: [
                      TextSourceAttribution('OpenStreetMap contributors'),
                    ],
                  ),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: 12,
              child: _TrackingBanner(
                tracking: widget.tracking,
                now: widget.clock(),
              ),
            ),
            Positioned(
              right: 16,
              top: 84,
              child: Column(
                children: [
                  FloatingActionButton.small(
                    heroTag: 'map-fit',
                    tooltip: 'Voir toute la tournée',
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.navy,
                    onPressed: () => _fit(points),
                    child: const Icon(Icons.zoom_out_map_rounded),
                  ),
                  const SizedBox(height: 8),
                  FloatingActionButton.small(
                    heroTag: 'map-me',
                    tooltip: 'Ma position',
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.navy,
                    onPressed: _centerOnDriver,
                    child: const Icon(Icons.my_location_rounded),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: _RouteSummary(
                route: route,
                loading: !snapshot.hasData,
                error: snapshot.hasError,
                onOpen: _open,
                plan: plan,
                planning: _planning,
                onOptimize: () => _optimize(all),
                onClearPlan: _clearPlan,
                onNavigate: _navigateTo,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One mission placed on the map, with its rank in the day.
class MapStop {
  const MapStop(this.rank, this.mission, this.point);

  final int rank;
  final Mission mission;
  final LatLng point;

  bool get done => mission.status.isFinal;
}

/// Stops and lines of the day, computed from the missions.
class MapRoute {
  const MapRoute({
    required this.stops,
    required this.dayLine,
    required this.remainingLine,
    required this.next,
    required this.withoutLocation,
    this.distanceToNextKm,
  });

  /// Missions with a location, cancelled ones excluded, in time order.
  final List<MapStop> stops;

  /// All stops in order.
  final List<LatLng> dayLine;

  /// Driver position, then the stops not finished yet.
  final List<LatLng> remainingLine;

  /// First stop not finished yet.
  final MapStop? next;

  /// Straight-line distance from the driver to [next], when known.
  final double? distanceToNextKm;

  /// Missions of the day that cannot be drawn (no location).
  final int withoutLocation;

  /// [order]: mission ids in the order to follow (optimized tour);
  /// otherwise by time window. Missions done first keep their place.
  static MapRoute build(
    List<Mission> missions,
    LatLng? driver, {
    List<String>? order,
  }) {
    final ordered =
        missions.where((m) => m.status != MissionStatus.annulee).toList()
          ..sort((a, b) => a.timeWindowStart.compareTo(b.timeWindowStart));
    if (order != null && order.isNotEmpty) {
      int rank(Mission m) {
        final i = order.indexOf(m.id);
        return i < 0 ? order.length : i;
      }

      // Done missions first (by time), then the plan's order.
      final done = ordered.where((m) => m.status.isFinal).toList();
      final open = ordered.where((m) => !m.status.isFinal).toList();
      final byPlan = [for (final (i, m) in open.indexed) (rank(m), i, m)]
        ..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
      ordered
        ..clear()
        ..addAll(done)
        ..addAll(byPlan.map((e) => e.$3));
    }
    final stops = <MapStop>[];
    for (final m in ordered) {
      // Where the driver goes next (laundry or locker); the locker once
      // done.
      final stop = m.currentStop;
      final point = stop != null && stop.canNavigate
          ? LatLng(stop.latitude!, stop.longitude!)
          : m.hasLocation
          ? LatLng(m.latitude!, m.longitude!)
          : null;
      if (point != null) stops.add(MapStop(stops.length + 1, m, point));
    }
    final open = stops.where((s) => !s.done).toList();
    final next = open.isEmpty ? null : open.first;
    return MapRoute(
      stops: stops,
      dayLine: [for (final s in stops) s.point],
      remainingLine: [?driver, for (final s in open) s.point],
      next: next,
      distanceToNextKm: next == null || driver == null
          ? null
          : ServiceZone.distanceKm(
              driver.latitude,
              driver.longitude,
              next.point.latitude,
              next.point.longitude,
            ),
      withoutLocation: ordered.length - stops.length,
    );
  }
}

class _StopMarker extends StatelessWidget {
  const _StopMarker({required this.stop, required this.onTap});

  final MapStop stop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = stop.done ? AppColors.muted : stop.mission.status.color;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: stop.done ? Colors.white : color,
          border: Border.all(color: stop.done ? color : Colors.white, width: 3),
          boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black26)],
        ),
        alignment: Alignment.center,
        child: stop.done
            ? Icon(Icons.check_rounded, size: 18, color: color)
            : Text(
                '${stop.rank}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
      ),
    );
  }
}

class _DriverMarker extends StatelessWidget {
  const _DriverMarker({required this.live, this.heading});

  final bool live;
  final double? heading;

  @override
  Widget build(BuildContext context) {
    final color = live ? const Color(0xFF1E88E5) : AppColors.muted;
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.2),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
        ),
        child: heading == null
            ? null
            : Transform.rotate(
                angle: heading! * 3.1415926535 / 180,
                child: const Icon(
                  Icons.navigation_rounded,
                  size: 11,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }
}

class _TrackingBanner extends StatelessWidget {
  const _TrackingBanner({required this.tracking, required this.now});

  final DriverTrackingService tracking;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final (color, icon, text) = switch (tracking.state) {
      TrackingState.on => (
        missionSuccess,
        Icons.gps_fixed_rounded,
        tracking.lastSentAt == null
            ? 'Suivi actif'
            : 'Suivi actif · envoi il y a '
                  '${now.difference(tracking.lastSentAt!).inSeconds.clamp(0, 999)} s',
      ),
      TrackingState.starting => (
        AppColors.cyan,
        Icons.gps_not_fixed_rounded,
        'Activation du suivi…',
      ),
      TrackingState.failed => (
        missionDanger,
        Icons.gps_off_rounded,
        tracking.error ?? 'Suivi indisponible',
      ),
      TrackingState.off => (
        AppColors.muted,
        Icons.gps_off_rounded,
        'Hors service : position non partagée',
      ),
    };
    return Material(
      elevation: 4,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(14),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteSummary extends StatelessWidget {
  const _RouteSummary({
    required this.route,
    required this.loading,
    required this.error,
    required this.onOpen,
    required this.plan,
    required this.planning,
    required this.onOptimize,
    required this.onClearPlan,
    required this.onNavigate,
  });

  final MapRoute route;
  final bool loading;
  final bool error;
  final ValueChanged<Mission> onOpen;
  final TourPlan? plan;
  final bool planning;
  final VoidCallback onOptimize;
  final VoidCallback onClearPlan;
  final ValueChanged<Mission> onNavigate;

  @override
  Widget build(BuildContext context) {
    final next = route.next;
    final done = route.stops.where((s) => s.done).length;
    final nextTip = next == null ? null : plan?.stops[next.mission.id]?.tip;
    Widget body;
    if (error) {
      body = const Text('Impossible de charger les missions du jour.');
    } else if (loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (route.stops.isEmpty) {
      body = Text(
        route.withoutLocation > 0
            ? '${route.withoutLocation} mission(s) aujourd’hui, sans position '
                  'sur la carte.'
            : 'Aucune mission aujourd’hui.',
        style: const TextStyle(color: AppColors.muted),
      );
    } else {
      final km = route.distanceToNextKm;
      final minutes = km == null
          ? null
          : (km * _roadFactor / _estimateSpeedKmh * 60).round();
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tournée du jour · $done/${route.stops.length} terminée(s)',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
              if (plan != null)
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 14,
                      color: _aiPurple,
                    ),
                    SizedBox(width: 4),
                    Text(
                      'Ordre optimisé par l’IA',
                      style: TextStyle(
                        color: _aiPurple,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (plan != null) ...[
            const SizedBox(height: 8),
            TourPlanBanner(plan: plan!, onClear: onClearPlan),
          ],
          const SizedBox(height: 6),
          if (next == null)
            const Text(
              'Toutes les missions sont terminées. Bravo !',
              style: TextStyle(
                color: missionSuccess,
                fontWeight: FontWeight.w800,
              ),
            )
          else
            InkWell(
              onTap: () => onOpen(next.mission),
              borderRadius: BorderRadius.circular(12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: next.mission.status.color,
                    child: Text(
                      '${next.rank}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Prochaine : ${next.mission.type.label} · '
                          '${next.mission.residentName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          [
                            '${formatHm(next.mission.timeWindowStart)}–'
                                '${formatHm(next.mission.timeWindowEnd)}',
                            next.mission.currentStop?.title ??
                                'Casier ${next.mission.lockerId}',
                            if (plan?.stops[next.mission.id] case final s?)
                              'arrivée ~${s.eta}'
                            else if (km != null)
                              '${km.toStringAsFixed(1)} km · ~$minutes min',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.muted,
                  ),
                ],
              ),
            ),
          if (nextTip != null) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.tips_and_updates_outlined,
                  size: 16,
                  color: _aiPurple,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    nextTip,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _aiPurple, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (next != null)
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('map-gps-next'),
                    style: FilledButton.styleFrom(
                      backgroundColor: navBlue,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: next.mission.currentStop?.canNavigate == true
                        ? () => onNavigate(next.mission)
                        : null,
                    icon: const Icon(Icons.navigation_rounded, size: 18),
                    label: Text(
                      'GPS · étape ${next.rank}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              if (next != null) const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('map-optimize'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _aiPurple,
                    side: const BorderSide(color: _aiPurple),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: planning || next == null ? null : onOptimize,
                  icon: planning
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: Text(
                    planning
                        ? 'Calcul…'
                        : plan == null
                        ? 'Optimiser (IA)'
                        : 'Recalculer',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
          if (route.withoutLocation > 0) ...[
            const SizedBox(height: 6),
            Text(
              '${route.withoutLocation} mission(s) sans position non affichée(s).',
              style: const TextStyle(color: AppColors.muted, fontSize: 11.5),
            ),
          ],
        ],
      );
    }
    return Material(
      elevation: 6,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(18),
      color: Colors.white,
      child: Padding(padding: const EdgeInsets.all(14), child: body),
    );
  }
}

/// The AI's explanation of the tour and what it gains.
class TourPlanBanner extends StatelessWidget {
  const TourPlanBanner({super.key, required this.plan, required this.onClear});

  final TourPlan plan;
  final VoidCallback onClear;

  void _details(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, color: _aiPurple),
                  SizedBox(width: 8),
                  Text(
                    'Tournée optimisée',
                    style: TextStyle(
                      color: AppColors.navy,
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(plan.summary, style: const TextStyle(color: AppColors.navy)),
              const SizedBox(height: 12),
              _Compare(
                label: 'Ordre IA',
                end: plan.end,
                km: plan.totalKm,
                late: plan.lateCount,
                highlight: true,
              ),
              const SizedBox(height: 6),
              _Compare(
                label: 'Par créneau',
                end: plan.usualEnd,
                km: plan.usualKm,
                late: plan.usualLateCount,
              ),
              const SizedBox(height: 10),
              Text(
                plan.fromRoads
                    ? 'Temps de trajet réels sur la route (OpenStreetMap).'
                    : 'Temps estimés à vol d’oiseau (serveur de routes '
                          'indisponible).',
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              if (!plan.explained)
                const Text(
                  'Explication IA indisponible : l’ordre reste optimisé.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onClear();
                  },
                  icon: const Icon(Icons.undo_rounded),
                  label: const Text('Revenir à l’ordre des créneaux'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gains = [
      if (plan.gainMin > 0) '−${plan.gainMin} min',
      if (plan.gainKm > 0)
        '−${plan.gainKm.toStringAsFixed(1).replaceAll('.', ',')} km',
    ];
    return InkWell(
      key: const Key('tour-plan-banner'),
      onTap: () => _details(context),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _aiPurple.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              plan.summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.navy, fontSize: 12.5),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _Pill('Fin ~${plan.end}'),
                _Pill(
                  '${plan.totalKm.toStringAsFixed(1).replaceAll('.', ',')} km',
                ),
                _Pill(
                  plan.lateCount == 0
                      ? '0 retard'
                      : '${plan.lateCount} retard(s)',
                  color: plan.lateCount == 0 ? missionSuccess : missionDanger,
                ),
                for (final g in gains) _Pill(g, color: missionSuccess),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {this.color = _aiPurple});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _Compare extends StatelessWidget {
  const _Compare({
    required this.label,
    required this.end,
    required this.km,
    required this.late,
    this.highlight = false,
  });

  final String label;
  final String end;
  final double km;
  final int late;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: highlight ? _aiPurple : AppColors.muted,
      fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
    );
    return Row(
      children: [
        SizedBox(width: 100, child: Text(label, style: style)),
        Expanded(child: Text('fin ~$end', style: style)),
        Expanded(
          child: Text(
            '${km.toStringAsFixed(1).replaceAll('.', ',')} km',
            style: style,
          ),
        ),
        Text('$late retard(s)', style: style),
      ],
    );
  }
}
