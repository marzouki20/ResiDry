import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../../database/firebase_connection.dart';
import 'driver_location_service.dart';

/// A position worth sending, independent of the plugin type (for tests).
class TrackedPosition {
  const TrackedPosition({
    required this.latitude,
    required this.longitude,
    required this.timestamp,
    this.speed,
    this.accuracy,
    this.heading,
  });

  factory TrackedPosition.fromGeolocator(Position p) => TrackedPosition(
    latitude: p.latitude,
    longitude: p.longitude,
    timestamp: p.timestamp,
    // Plugins report -1 or 0 when unknown.
    speed: p.speed >= 0 ? p.speed : null,
    accuracy: p.accuracy > 0 ? p.accuracy : null,
    heading: p.heading >= 0 ? p.heading : null,
  );

  final double latitude;
  final double longitude;

  /// When the phone measured it (not when it reached the server).
  final DateTime timestamp;

  /// Metres per second.
  final double? speed;

  /// Metres.
  final double? accuracy;

  /// Degrees from north.
  final double? heading;
}

enum TrackingState { off, starting, on, failed }

/// Sends the on-duty driver's position every [interval]:
///
/// - `drivers/{uid}.location`: latest position (GeoPoint + updated_at), for
///   the live map and dispatch;
/// - `drivers/{uid}/positions/{auto}`: one point per send (lat, lng, speed,
///   timestamp), the history kept for route analysis / AI later.
///
/// On Android the stream runs in a foreground service with a permanent
/// notification, so it keeps going with the screen off. Firestore queues the
/// writes while offline and sends them when the network is back.
class DriverTrackingService extends ChangeNotifier {
  DriverTrackingService({
    this.firestore,
    String? Function()? uid,
    Stream<TrackedPosition> Function(Duration interval)? positions,
    this.locationService = const DriverLocationService(),
    this.interval = const Duration(seconds: 20),
    DateTime Function()? clock,
  }) : _uid = uid ?? (() => FirebaseConnection.auth.currentUser?.uid),
       _positions = positions ?? _geolocatorStream,
       _clock = clock ?? DateTime.now;

  /// Null: the app's Firestore.
  final FirebaseFirestore? firestore;
  final String? Function() _uid;
  final Stream<TrackedPosition> Function(Duration) _positions;
  final DriverLocationService locationService;
  final DateTime Function() _clock;

  /// Minimum time between two sends.
  final Duration interval;

  StreamSubscription<TrackedPosition>? _subscription;
  TrackingState _state = TrackingState.off;
  String? _error;
  TrackedPosition? _last;
  DateTime? _lastSentAt;
  int _sent = 0;

  TrackingState get state => _state;
  bool get isOn => _state == TrackingState.on;
  String? get error => _error;

  /// Latest position received (sent or not).
  TrackedPosition? get lastPosition => _last;
  DateTime? get lastSentAt => _lastSentAt;

  /// Points sent since [start].
  int get sentCount => _sent;

  FirebaseFirestore get _db => firestore ?? FirebaseConnection.firestore;

  /// Turns location on (permission + GPS), then starts the stream. Returns
  /// false, with [error] set, when it cannot.
  Future<bool> start() async {
    if (_state == TrackingState.on || _state == TrackingState.starting) {
      return true;
    }
    final uid = _uid();
    if (uid == null) {
      _fail('Session expirée : reconnectez-vous.');
      return false;
    }
    _state = TrackingState.starting;
    _error = null;
    notifyListeners();

    final check = await locationService.currentPosition();
    if (!check.ok) {
      _fail(check.issue!.message);
      return false;
    }
    _sent = 0;
    _lastSentAt = null;
    // Send the first point right away, then follow the stream.
    await _onPosition(uid, TrackedPosition.fromGeolocator(check.position!));
    _subscription = _positions(interval).listen(
      (position) => _onPosition(uid, position),
      onError: (Object error) {
        debugPrint('Driver tracking stream error: $error');
        _fail('Position indisponible. Vérifiez la localisation.');
        _subscription?.cancel();
        _subscription = null;
      },
    );
    _state = TrackingState.on;
    notifyListeners();
    return true;
  }

  /// Stops the stream, which also removes the Android notification.
  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
    _state = TrackingState.off;
    notifyListeners();
  }

  void _fail(String message) {
    _state = TrackingState.failed;
    _error = message;
    notifyListeners();
  }

  Future<void> _onPosition(String uid, TrackedPosition position) async {
    _last = position;
    final now = _clock();
    final last = _lastSentAt;
    // The platform may deliver more often than asked: keep one per interval.
    if (last != null && now.difference(last) < interval) {
      notifyListeners();
      return;
    }
    _lastSentAt = now;
    _sent++;
    notifyListeners();
    try {
      await send(uid, position);
    } on FirebaseException catch (error) {
      debugPrint('Driver tracking write failed: ${error.code}');
    }
  }

  /// One send: latest location on the driver, one point in the history.
  @visibleForTesting
  Future<void> send(String uid, TrackedPosition p) {
    final driver = _db.collection('drivers').doc(uid);
    final batch = _db.batch()
      ..update(driver, {
        'location': {
          'geopoint': GeoPoint(p.latitude, p.longitude),
          'updated_at': FieldValue.serverTimestamp(),
          'speed': p.speed,
          'accuracy': p.accuracy,
          'heading': p.heading,
        },
      })
      ..set(driver.collection('positions').doc(), {
        'lat': p.latitude,
        'lng': p.longitude,
        'speed': p.speed,
        'accuracy': p.accuracy,
        'heading': p.heading,
        'timestamp': Timestamp.fromDate(p.timestamp),
        'received_at': FieldValue.serverTimestamp(),
      });
    return batch.commit();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  static Stream<TrackedPosition> _geolocatorStream(Duration interval) {
    final LocationSettings settings = switch (defaultTargetPlatform) {
      TargetPlatform.android => AndroidSettings(
        accuracy: LocationAccuracy.high,
        intervalDuration: interval,
        // Keeps the stream alive with the screen off.
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'ResiDry · En service',
          notificationText:
              'Votre position est partagée pendant vos livraisons.',
          notificationChannelName: 'Suivi des livraisons',
          enableWakeLock: true,
          setOngoing: true,
        ),
      ),
      TargetPlatform.iOS || TargetPlatform.macOS => AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
        pauseLocationUpdatesAutomatically: false,
      ),
      _ => const LocationSettings(accuracy: LocationAccuracy.high),
    };
    return Geolocator.getPositionStream(locationSettings: settings)
        .map(TrackedPosition.fromGeolocator);
  }
}
