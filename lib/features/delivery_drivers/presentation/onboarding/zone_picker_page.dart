import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/driver_location_service.dart';
import '../../data/place_search_service.dart';
import '../../domain/driver_onboarding_draft.dart';
import '../../domain/service_zone.dart';
import '../../domain/tunisia.dart';
import '../../domain/zone_insights.dart';
import 'widgets/zone_map.dart';

const _danger = Color(0xFFE45858);
const _warning = Color(0xFFE77B32);

/// Full-screen zone picker, limited to Tunisia: search a city, a
/// neighbourhood or a governorate, drag the map under the pin, pick a
/// radius, apply. Returns the chosen [ServiceZone] with `Navigator.pop`.
class ZonePickerPage extends StatefulWidget {
  const ZonePickerPage({
    super.key,
    this.initialZone,
    this.vehicle,
    this.startPosition,
    this.searchService,
    this.locationService = const DriverLocationService(),
  });

  final ServiceZone? initialZone;

  /// The driver's vehicle, for travel times and radius advice.
  final VehicleType? vehicle;

  /// The driver's current position, used as centre when no zone exists.
  final LatLng? startPosition;

  final PlaceSearchService? searchService;
  final DriverLocationService locationService;

  static Future<ServiceZone?> open(
    BuildContext context, {
    ServiceZone? initialZone,
    VehicleType? vehicle,
    LatLng? startPosition,
  }) {
    return Navigator.of(context).push<ServiceZone>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ZonePickerPage(
          initialZone: initialZone,
          vehicle: vehicle,
          startPosition: startPosition,
        ),
      ),
    );
  }

  @override
  State<ZonePickerPage> createState() => _ZonePickerPageState();
}

class _ZonePickerPageState extends State<ZonePickerPage> {
  final _mapController = MapController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  late final PlaceSearchService _search =
      widget.searchService ?? PlaceSearchService();

  late ServiceZone _zone = _initialZone();
  List<PlaceSuggestion> _suggestions = const [];
  bool _searching = false;
  bool _locating = false;
  bool _resolvingLabel = false;
  Timer? _searchDebounce;
  Timer? _reverseDebounce;

  LatLng get _center => LatLng(_zone.latitude, _zone.longitude);
  bool get _inTunisia => Tunisia.contains(_zone.latitude, _zone.longitude);

  ServiceZone _initialZone() {
    final zone = widget.initialZone;
    if (zone != null && Tunisia.contains(zone.latitude, zone.longitude)) {
      final max = ZoneInsights.maxRadiusKm(widget.vehicle);
      return zone.radiusKm > max ? zone.copyWith(radiusKm: max) : zone;
    }
    final start = widget.startPosition;
    final radius = _defaultRadius();
    if (start != null && Tunisia.contains(start.latitude, start.longitude)) {
      return ServiceZone(
        label: 'Ma position',
        latitude: start.latitude,
        longitude: start.longitude,
        radiusKm: radius,
      );
    }
    return ServiceZone.fallback.copyWith(radiusKm: radius);
  }

  double _defaultRadius() => ZoneInsights.defaultRadiusKm(widget.vehicle);

  @override
  void initState() {
    super.initState();
    _searchController.text = _zone.label;
    _searchFocus.addListener(() {
      if (!_searchFocus.hasFocus) setState(() => _suggestions = const []);
    });
    if (_zone.governorate == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _resolveDetails());
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _reverseDebounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _fitZone() {
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: zoneBounds(_center, _zone.radiusKm),
        padding: const EdgeInsets.fromLTRB(36, 110, 36, 36),
      ),
    );
  }

  void _onQueryChanged(String value) {
    _searchDebounce?.cancel();
    if (value.trim().length < 2) {
      setState(() {
        _suggestions = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    // Debounce: one request after the driver stops typing (Nominatim policy).
    _searchDebounce = Timer(const Duration(milliseconds: 650), () async {
      try {
        final results = await _search.search(value);
        if (!mounted || _searchController.text != value) return;
        setState(() => _suggestions = results);
        if (results.isEmpty) _showError('Aucun résultat en Tunisie.');
      } catch (_) {
        if (mounted) {
          _showError('Recherche indisponible. Vérifiez la connexion.');
        }
      } finally {
        if (mounted) setState(() => _searching = false);
      }
    });
  }

  void _moveTo({
    required String label,
    required double latitude,
    required double longitude,
    String? governorate,
  }) {
    _searchFocus.unfocus();
    setState(() {
      _zone = _zone.copyWith(
        label: label,
        latitude: latitude,
        longitude: longitude,
        governorate: governorate,
        delegation: null,
        clearArea: true,
      );
      _searchController.text = label;
      _suggestions = const [];
    });
    _fitZone();
    _resolveDetails(keepLabel: true);
  }

  void _selectSuggestion(PlaceSuggestion place) => _moveTo(
    label: place.title,
    latitude: place.latitude,
    longitude: place.longitude,
  );

  void _onMapMoved(MapCamera camera, bool hasGesture) {
    if (!hasGesture) return;
    setState(() {
      _zone = _zone.copyWith(
        latitude: camera.center.latitude,
        longitude: camera.center.longitude,
      );
      _resolvingLabel = true;
    });
    _reverseDebounce?.cancel();
    _reverseDebounce = Timer(
      const Duration(milliseconds: 900),
      _resolveDetails,
    );
  }

  /// Names the area under the pin: label, delegation and governorate.
  Future<void> _resolveDetails({bool keepLabel = false}) async {
    if (!_inTunisia) {
      setState(() => _resolvingLabel = false);
      return;
    }
    setState(() => _resolvingLabel = true);
    final latitude = _zone.latitude, longitude = _zone.longitude;
    final details = await _search.reverse(latitude, longitude);
    if (!mounted) return;
    // The map moved again meanwhile: a newer request will answer.
    if (_zone.latitude != latitude || _zone.longitude != longitude) return;
    setState(() {
      _resolvingLabel = false;
      if (details == null) return;
      _zone = _zone.copyWith(
        label: keepLabel || details.label.isEmpty ? null : details.label,
        governorate: details.governorate ?? _zone.governorate,
        delegation: details.delegation,
        clearArea: true,
      );
      if (!keepLabel) _searchController.text = _zone.label;
    });
  }

  /// Live while sliding: only the circle changes, the camera stays still.
  void _setRadius(double km) {
    final snapped = ZoneInsights.snapRadius(km);
    if (snapped == _zone.radiusKm) return;
    setState(() => _zone = _zone.copyWith(radiusKm: snapped));
  }

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    final result = await widget.locationService.currentPosition();
    if (!mounted) return;
    setState(() => _locating = false);
    if (!result.ok) {
      _showError(result.issue!.message);
      return;
    }
    final position = result.position!;
    if (!Tunisia.contains(position.latitude, position.longitude)) {
      _showError(
        'Vous êtes hors de Tunisie : choisissez une zone sur la carte.',
      );
      return;
    }
    _moveTo(
      label: 'Ma position',
      latitude: position.latitude,
      longitude: position.longitude,
    );
    _resolveDetails();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Zone d’intervention',
          style: TextStyle(color: AppColors.navy, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Fermer',
          icon: const Icon(Icons.close_rounded, color: AppColors.navy),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                // Must start inside Tunisia, or the constraint below fails.
                initialCenter: _center,
                initialZoom: 11,
                initialCameraFit: CameraFit.bounds(
                  bounds: zoneBounds(_center, _zone.radiusKm),
                  padding: const EdgeInsets.fromLTRB(36, 110, 36, 36),
                ),
                minZoom: 6,
                maxZoom: 18,
                // The centre can never leave Tunisia. (`contain` would lock
                // the map whenever the screen shows more than the country.)
                cameraConstraint: const _CentreInTunisia(),
                onPositionChanged: _onMapMoved,
                onTap: (_, _) => _searchFocus.unfocus(),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
              ),
              children: [
                osmTileLayer(),
                tunisiaMaskLayer(),
                zoneCircleLayer(_center, _zone.radiusKm),
                const RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution('OpenStreetMap contributors'),
                  ],
                ),
              ],
            ),
          ),
          // Pin fixed at the centre: the driver moves the map under it.
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 40),
                child: Icon(
                  Icons.location_on_rounded,
                  color: _inTunisia ? AppColors.coral : AppColors.muted,
                  size: 44,
                  shadows: const [Shadow(blurRadius: 8, color: Colors.black26)],
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            top: 12,
            child: _SearchPanel(
              controller: _searchController,
              focusNode: _searchFocus,
              searching: _searching,
              suggestions: _suggestions,
              onChanged: _onQueryChanged,
              onSelect: _selectSuggestion,
            ),
          ),
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton.small(
              heroTag: 'zone-my-location',
              tooltip: 'Ma position',
              backgroundColor: Colors.white,
              foregroundColor: AppColors.navy,
              onPressed: _locating ? null : _useMyLocation,
              child: _locating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: _ZoneSummaryPanel(
          zone: _zone,
          vehicle: widget.vehicle,
          inTunisia: _inTunisia,
          resolving: _resolvingLabel,
          onRadius: _setRadius,
          onRadiusEnd: (_) => _fitZone(),
          onApply: () => Navigator.of(context).pop(_zone),
        ),
      ),
    );
  }
}

class _ZoneSummaryPanel extends StatelessWidget {
  const _ZoneSummaryPanel({
    required this.zone,
    required this.vehicle,
    required this.inTunisia,
    required this.resolving,
    required this.onRadius,
    required this.onRadiusEnd,
    required this.onApply,
  });

  final ServiceZone zone;
  final VehicleType? vehicle;
  final bool inTunisia;
  final bool resolving;
  final ValueChanged<double> onRadius;
  final ValueChanged<double> onRadiusEnd;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final area = [
      zone.delegation,
      if (zone.governorate != null) 'Gouvernorat de ${zone.governorate}',
    ].whereType<String>().join(' · ');
    final advice = ZoneInsights.radiusAdvice(vehicle, zone.radiusKm);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            zone.label.isEmpty ? 'Zone sélectionnée' : zone.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.navy,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            resolving
                ? 'Recherche de l’adresse…'
                : area.isEmpty
                ? 'Tunisie'
                : area,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          RadiusSlider(
            radiusKm: zone.radiusKm,
            vehicle: vehicle,
            onChanged: onRadius,
            onChangeEnd: onRadiusEnd,
          ),
          const SizedBox(height: 8),
          ZoneStatsRow(zone: zone, vehicle: vehicle, showRadius: false),
          if (!inTunisia) ...[
            const SizedBox(height: 10),
            const _Banner(
              color: _danger,
              icon: Icons.wrong_location_outlined,
              text: 'Ce point est hors de Tunisie. Déplacez la carte.',
            ),
          ] else if (advice != null) ...[
            const SizedBox(height: 10),
            _Banner(
              color: _warning,
              icon: Icons.info_outline_rounded,
              text: advice,
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.navy,
              disabledBackgroundColor: AppColors.line,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: resolving || !inTunisia ? null : onApply,
            child: const Text(
              'Appliquer',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }
}

/// Radius, surface and crossing time of a zone, as three small tiles.
class ZoneStatsRow extends StatelessWidget {
  const ZoneStatsRow({
    super.key,
    required this.zone,
    this.vehicle,
    this.showRadius = true,
  });

  final ServiceZone zone;
  final VehicleType? vehicle;

  /// False in the picker, where the slider already shows the radius.
  final bool showRadius;

  @override
  Widget build(BuildContext context) {
    final vehicle = this.vehicle;
    return Row(
      children: [
        if (showRadius) ...[
          Expanded(
            child: _StatTile(
              icon: Icons.radio_button_checked_rounded,
              label: 'Rayon',
              value: zone.radiusLabel,
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: _StatTile(
            icon: Icons.crop_free_rounded,
            label: 'Surface',
            value: ZoneInsights.formatArea(zone),
          ),
        ),
        if (vehicle != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: _StatTile(
              icon: vehicle.icon,
              label: 'Traversée',
              value:
                  '~${ZoneInsights.formatDuration(ZoneInsights.crossingTime(vehicle, zone.radiusKm))}',
            ),
          ),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.cyan),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted, fontSize: 11),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.color, required this.icon, required this.text});

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchPanel extends StatelessWidget {
  const _SearchPanel({
    required this.controller,
    required this.focusNode,
    required this.searching,
    required this.suggestions,
    required this.onChanged,
    required this.onSelect,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool searching;
  final List<PlaceSuggestion> suggestions;
  final ValueChanged<String> onChanged;
  final ValueChanged<PlaceSuggestion> onSelect;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 6,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(18),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Ville, quartier ou adresse en Tunisie',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: searching
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Effacer',
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          controller.clear();
                          onChanged('');
                          focusNode.requestFocus();
                        },
                      ),
                filled: true,
                fillColor: AppColors.canvas,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            if (suggestions.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(top: 6),
                  itemCount: suggestions.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final place = suggestions[index];
                    return ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.location_on_outlined,
                        color: AppColors.muted,
                      ),
                      title: Text(
                        place.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      subtitle: place.subtitle.isEmpty
                          ? null
                          : Text(
                              place.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                      onTap: () => onSelect(place),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Continuous radius control, limited by what the vehicle can serve, with
/// the travel time next to the distance and the advised range marked.
class RadiusSlider extends StatelessWidget {
  const RadiusSlider({
    super.key,
    required this.radiusKm,
    required this.vehicle,
    required this.onChanged,
    this.onChangeEnd,
  });

  final double radiusKm;
  final VehicleType? vehicle;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final vehicle = this.vehicle;
    const min = ZoneInsights.minRadiusKm;
    final max = ZoneInsights.maxRadiusKm(vehicle);
    final value = radiusKm.clamp(min, max).toDouble();
    final advised = vehicle == null
        ? null
        : ZoneInsights.recommendedMaxRadiusKm[vehicle]!;
    final tooFar = advised != null && value > advised;
    final colour = tooFar ? _warning : AppColors.cyan;
    final km = value.toStringAsFixed(value % 1 == 0 ? 0 : 1);
    // Time to reach the edge of the zone from its centre.
    final reach = vehicle == null
        ? null
        : ZoneInsights.formatDuration(
            ZoneInsights.crossingTime(vehicle, value / 2),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Expanded(
              child: Text(
                'Distance maximale',
                style: TextStyle(
                  color: AppColors.navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '$km km',
              style: TextStyle(
                color: colour,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            if (reach != null)
              Text(
                '  ·  ~$reach',
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: colour,
            thumbColor: colour,
            inactiveTrackColor: AppColors.line,
            overlayColor: colour.withValues(alpha: 0.12),
            trackHeight: 5,
            showValueIndicator: ShowValueIndicator.never,
          ),
          child: Slider(
            value: value,
            min: min,
            max: max,
            semanticFormatterCallback: (v) => '${v.toStringAsFixed(1)} km',
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Row(
            children: [
              Text('${min.toStringAsFixed(0)} km', style: _small),
              Expanded(
                child: Text(
                  advised == null
                      ? 'Missions jusqu’à cette distance de votre point de départ'
                      : 'Conseillé : ${advised.toStringAsFixed(0)} km max en '
                            '${vehicle!.label.toLowerCase()}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _small,
                ),
              ),
              Text('${max.toStringAsFixed(0)} km', style: _small),
            ],
          ),
        ),
      ],
    );
  }
}

const _small = TextStyle(color: AppColors.muted, fontSize: 11.5);

/// Keeps the map centre inside Tunisia. Unlike `containCenter`, it returns
/// the same camera when nothing changes, as flutter_map expects on rebuild.
class _CentreInTunisia extends CameraConstraint {
  const _CentreInTunisia();

  @override
  MapCamera? constrain(MapCamera camera) {
    final centre = camera.center;
    final lat = centre.latitude.clamp(Tunisia.south, Tunisia.north).toDouble();
    final lng = centre.longitude.clamp(Tunisia.west, Tunisia.east).toDouble();
    if (lat == centre.latitude && lng == centre.longitude) return camera;
    return camera.withPosition(center: LatLng(lat, lng));
  }
}
