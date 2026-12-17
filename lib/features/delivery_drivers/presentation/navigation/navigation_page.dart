import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/driver_tracking_service.dart';
import '../../data/route_service.dart';
import '../../domain/navigation_progress.dart';
import '../missions/mission_ui.dart';
import '../onboarding/widgets/zone_map.dart';

const navBlue = Color(0xFF1A73E8);

/// Raised when the position cannot be read, with a message for the driver.
class NavLocationException implements Exception {
  const NavLocationException(this.message, {this.openSettings = false});

  final String message;

  /// The fix is in the phone settings (location off or denied forever).
  final bool openSettings;
}

/// Turn-by-turn GPS inside the app: computes the route to [destination],
/// follows the driver live, tells the next maneuver, computes the route
/// again when they leave it and detects the arrival.
class NavigationPage extends StatefulWidget {
  const NavigationPage({
    super.key,
    required this.destination,
    required this.title,
    this.address,
    this.profile = RouteProfile.car,
    this.routeService,
    this.currentPosition,
    this.positions,
    this.arrivalActionLabel,
    this.onArrivalAction,
    this.clock = DateTime.now,
  });

  final LatLng destination;
  final String title;
  final String? address;
  final RouteProfile profile;

  /// Null: the free OSRM servers.
  final RouteService? routeService;

  /// Null: the phone GPS (asks for permission).
  final Future<TrackedPosition> Function()? currentPosition;
  final Stream<TrackedPosition> Function()? positions;

  /// Offered once arrived, e.g. « Je suis arrivé au casier ».
  final String? arrivalActionLabel;
  final Future<void> Function()? onArrivalAction;
  final DateTime Function() clock;

  static Future<void> open(
    BuildContext context, {
    required LatLng destination,
    required String title,
    String? address,
    RouteProfile profile = RouteProfile.car,
    String? arrivalActionLabel,
    Future<void> Function()? onArrivalAction,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NavigationPage(
          destination: destination,
          title: title,
          address: address,
          profile: profile,
          arrivalActionLabel: arrivalActionLabel,
          onArrivalAction: onArrivalAction,
        ),
      ),
    );
  }

  @override
  State<NavigationPage> createState() => _NavigationPageState();
}

enum _Phase { locating, routing, ready, failed }

class _NavigationPageState extends State<NavigationPage> {
  late final RouteService _routes = widget.routeService ?? RouteService();
  final _map = MapController();

  _Phase _phase = _Phase.locating;
  String? _error;
  bool _errorOpensSettings = false;

  NavRoute? _route;
  NavigationProgress? _progress;
  TrackedPosition? _fix;
  StreamSubscription<TrackedPosition>? _subscription;

  bool _mapReady = false;
  bool _follow = true;
  double _rotation = 0;
  bool _rerouting = false;
  DateTime? _lastReroute;
  bool _arrived = false;
  bool _acting = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _phase = _Phase.locating;
      _error = null;
    });
    try {
      final fix = await (widget.currentPosition ?? _phonePosition)();
      if (!mounted) return;
      setState(() {
        _fix = fix;
        _phase = _Phase.routing;
      });
      final route = await _routes.route(
        _point(fix),
        widget.destination,
        profile: widget.profile,
      );
      if (!mounted) return;
      setState(() {
        _route = route;
        _progress = NavigationProgress.locate(route, _point(fix));
        _arrived = _progress!.arrived;
        _phase = _Phase.ready;
      });
      await _subscription?.cancel();
      _subscription = (widget.positions ?? _phonePositions)().listen(
        _onFix,
        onError: (Object _) {},
      );
    } on NavLocationException catch (error) {
      _fail(error.message, settings: error.openSettings);
    } on RouteException catch (error) {
      _fail(error.message);
    } catch (error) {
      _fail('Impossible de démarrer le GPS : $error');
    }
  }

  void _fail(String message, {bool settings = false}) {
    if (!mounted) return;
    setState(() {
      _phase = _Phase.failed;
      _error = message;
      _errorOpensSettings = settings;
    });
  }

  void _onFix(TrackedPosition fix) {
    final route = _route;
    if (route == null || !mounted) return;
    final here = _point(fix);
    final progress = NavigationProgress.locate(
      route,
      here,
      fromSegment: _progress?.segmentIndex ?? 0,
    );
    final arrivedNow = progress.arrived && !_arrived;
    setState(() {
      _fix = fix;
      _progress = progress;
      if (arrivedNow) _arrived = true;
    });
    if (arrivedNow) HapticFeedback.heavyImpact();

    final accurate = (fix.accuracy ?? 0) <= 40;
    final now = widget.clock();
    if (!_arrived &&
        progress.isOffRoute &&
        accurate &&
        !_rerouting &&
        (_lastReroute == null ||
            now.difference(_lastReroute!) > const Duration(seconds: 10))) {
      _reroute(here);
    }

    if (_follow) _moveCamera(fix, progress);
  }

  Future<void> _reroute(LatLng from) async {
    setState(() {
      _rerouting = true;
      _lastReroute = widget.clock();
    });
    try {
      final route = await _routes.route(
        from,
        widget.destination,
        profile: widget.profile,
      );
      if (!mounted) return;
      setState(() {
        _route = route;
        _progress = NavigationProgress.locate(route, from);
      });
    } on RouteException {
      // Keep the old route; the next fix will try again.
    } finally {
      if (mounted) setState(() => _rerouting = false);
    }
  }

  void _moveCamera(TrackedPosition fix, NavigationProgress? progress) {
    if (!_mapReady) return;
    // On the route, follow the snapped point so the arrow stays on the road.
    final center = progress != null && !progress.isOffRoute
        ? progress.snapped
        : _point(fix);
    final heading = fix.heading;
    if (heading != null && (fix.speed ?? 0) > 1.5) _rotation = -heading;
    _map.moveAndRotate(center, 17, _rotation);
  }

  void _recenter() {
    setState(() => _follow = true);
    final fix = _fix;
    if (fix != null) _moveCamera(fix, _progress);
  }

  void _overview() {
    final route = _route;
    if (route == null || !_mapReady) return;
    setState(() {
      _follow = false;
      _rotation = 0;
    });
    _map.rotate(0);
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints([
          ...route.points,
          if (_fix != null) _point(_fix!),
        ]),
        padding: const EdgeInsets.fromLTRB(40, 190, 40, 230),
      ),
    );
  }

  Future<void> _arrivalAction() async {
    final action = widget.onArrivalAction;
    if (action == null) return;
    setState(() => _acting = true);
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Échec : $error')));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: switch (_phase) {
        _Phase.locating => _loading('Recherche de votre position…'),
        _Phase.routing => _loading('Calcul de l’itinéraire…'),
        _Phase.failed => _failure(),
        _Phase.ready => _navigation(),
      },
    );
  }

  Widget _loading(String text) {
    return SafeArea(
      child: Stack(
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(
                  text,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.title,
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
          const Positioned(top: 4, left: 4, child: BackButton()),
        ],
      ),
    );
  }

  Widget _failure() {
    return SafeArea(
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.wrong_location_outlined,
                    color: missionDanger,
                    size: 52,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _error ?? 'Le GPS n’a pas pu démarrer.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.navy,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _start,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Réessayer'),
                  ),
                  if (_errorOpensSettings) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () async {
                        if (!await Geolocator.openLocationSettings()) {
                          await Geolocator.openAppSettings();
                        }
                      },
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Ouvrir les réglages'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const Positioned(top: 4, left: 4, child: BackButton()),
        ],
      ),
    );
  }

  Widget _navigation() {
    final route = _route!;
    final progress = _progress!;
    final fix = _fix!;
    final here = _point(fix);
    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: here,
            initialZoom: 17,
            onMapReady: () {
              _mapReady = true;
              _moveCamera(fix, progress);
            },
            onPositionChanged: (camera, hasGesture) {
              _rotation = camera.rotation;
              if (hasGesture && _follow) setState(() => _follow = false);
            },
          ),
          children: [
            osmTileLayer(),
            PolylineLayer(
              polylines: [
                Polyline(
                  points: route.points,
                  strokeWidth: 6,
                  color: const Color(0xFF9AA5B8),
                ),
                Polyline(
                  points: NavigationProgress.remainingLine(route, progress),
                  strokeWidth: 7,
                  color: navBlue,
                  borderStrokeWidth: 2.5,
                  borderColor: Colors.white,
                ),
              ],
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: widget.destination,
                  width: 44,
                  height: 44,
                  alignment: Alignment.topCenter,
                  rotate: true,
                  child: const Icon(
                    Icons.location_on_rounded,
                    color: missionDanger,
                    size: 44,
                  ),
                ),
                Marker(
                  point: progress.isOffRoute ? here : progress.snapped,
                  width: 46,
                  height: 46,
                  child: _DriverArrow(heading: fix.heading),
                ),
              ],
            ),
            const RichAttributionWidget(
              alignment: AttributionAlignment.bottomLeft,
              attributions: [
                TextSourceAttribution('OpenStreetMap contributors'),
                TextSourceAttribution('OSRM / FOSSGIS'),
              ],
            ),
          ],
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _arrived
                      ? _ArrivedBanner(title: widget.title)
                      : _InstructionBanner(progress: progress),
                  if (_rerouting) ...[
                    const SizedBox(height: 8),
                    const Center(child: _ReroutingChip()),
                  ],
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: _arrived ? 250 : 190,
          child: Column(
            children: [
              _RoundButton(
                tooltip: 'Vue d’ensemble',
                icon: Icons.alt_route_rounded,
                onPressed: _overview,
              ),
              if (!_follow) ...[
                const SizedBox(height: 10),
                _RoundButton(
                  tooltip: 'Recentrer',
                  icon: Icons.navigation_rounded,
                  color: navBlue,
                  onPressed: _recenter,
                ),
              ],
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _BottomPanel(
            progress: progress,
            title: widget.title,
            address: widget.address,
            profile: widget.profile,
            now: widget.clock(),
            arrived: _arrived,
            actionLabel: widget.arrivalActionLabel,
            acting: _acting,
            onAction: widget.onArrivalAction == null ? null : _arrivalAction,
            onClose: () => Navigator.of(context).maybePop(),
          ),
        ),
      ],
    );
  }

  static LatLng _point(TrackedPosition p) => LatLng(p.latitude, p.longitude);

  static Future<TrackedPosition> _phonePosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const NavLocationException(
        'La localisation du téléphone est désactivée. Activez-la pour '
        'utiliser le GPS.',
        openSettings: true,
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const NavLocationException(
        'ResiDry a besoin de votre position pour vous guider.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const NavLocationException(
        'L’accès à la position est bloqué. Autorisez-le dans les réglages '
        'de l’application.',
        openSettings: true,
      );
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        timeLimit: Duration(seconds: 20),
      ),
    );
    return TrackedPosition.fromGeolocator(position);
  }

  static Stream<TrackedPosition> _phonePositions() {
    final LocationSettings settings =
        defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 2,
            intervalDuration: const Duration(seconds: 1),
          )
        : const LocationSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 2,
          );
    return Geolocator.getPositionStream(locationSettings: settings)
        .map(TrackedPosition.fromGeolocator);
  }
}

class _InstructionBanner extends StatelessWidget {
  const _InstructionBanner({required this.progress});

  final NavigationProgress progress;

  @override
  Widget build(BuildContext context) {
    final next = progress.next;
    final after = progress.afterNext;
    return Material(
      color: const Color(0xFF0F5132),
      elevation: 6,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  next?.icon ?? Icons.straight_rounded,
                  color: Colors.white,
                  size: 44,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatNavDistance(progress.toNextM),
                        key: const Key('nav-distance-to-next'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        next?.instruction ?? 'Suivez l’itinéraire',
                        key: const Key('nav-instruction'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (after != null && !(next?.isArrival ?? true)) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text(
                    'Puis',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(width: 6),
                  Icon(after.icon, color: Colors.white70, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      after.instruction,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ArrivedBanner extends StatelessWidget {
  const _ArrivedBanner({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: missionSuccess,
      elevation: 6,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.flag_rounded, color: Colors.white, size: 40),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Vous êtes arrivé',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReroutingChip extends StatelessWidget {
  const _ReroutingChip();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 3,
      borderRadius: BorderRadius.circular(20),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 8),
            Text(
              'Recalcul de l’itinéraire…',
              style: TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({
    required this.progress,
    required this.title,
    required this.address,
    required this.profile,
    required this.now,
    required this.arrived,
    required this.actionLabel,
    required this.acting,
    required this.onAction,
    required this.onClose,
  });

  final NavigationProgress progress;
  final String title;
  final String? address;
  final RouteProfile profile;
  final DateTime now;
  final bool arrived;
  final String? actionLabel;
  final bool acting;
  final VoidCallback? onAction;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final eta = now.add(Duration(seconds: progress.remainingS.round()));
    return Material(
      color: Colors.white,
      elevation: 12,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!arrived)
                          Text.rich(
                            key: const Key('nav-summary'),
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: formatNavDuration(progress.remainingS),
                                  style: const TextStyle(
                                    color: missionSuccess,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                TextSpan(
                                  text:
                                      '  ·  ${formatNavDistance(progress.remainingM)}'
                                      '  ·  ${formatHm(eta)}',
                                  style: const TextStyle(
                                    color: AppColors.muted,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 2),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          [?address, profile.label].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filled(
                    tooltip: 'Quitter le GPS',
                    style: IconButton.styleFrom(
                      backgroundColor: missionDanger.withValues(alpha: 0.12),
                      foregroundColor: missionDanger,
                    ),
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              if (arrived && onAction != null && actionLabel != null) ...[
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: missionSuccess,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: acting ? null : onAction,
                    icon: acting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_circle_outline_rounded),
                    label: Text(
                      actionLabel!,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DriverArrow extends StatelessWidget {
  const _DriverArrow({required this.heading});

  final double? heading;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: navBlue.withValues(alpha: 0.35),
            blurRadius: 10,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Transform.rotate(
        angle: (heading ?? 0) * math.pi / 180,
        child: Icon(
          heading == null ? Icons.circle : Icons.navigation_rounded,
          color: navBlue,
          size: heading == null ? 22 : 32,
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.color = AppColors.navy,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 4,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: color),
      ),
    );
  }
}
