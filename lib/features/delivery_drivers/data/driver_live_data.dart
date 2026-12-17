import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/driver_insights.dart';
import '../models/incident.dart';
import '../models/mission.dart';

/// The signed-in driver's real data, kept live for the profile, the
/// notifications page and the badge on the bell: the `drivers/{uid}`
/// document, the phone from `users/{uid}`, all missions and incidents.
class DriverLiveData extends ChangeNotifier {
  DriverLiveData({
    required this.uid,
    required Stream<Map<String, dynamic>?> driver,
    required Stream<List<Mission>> missions,
    required Stream<List<Incident>> incidents,
    Future<String?>? phone,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _subs = [
      driver.listen((d) {
        _driver = d;
        _driverLoaded = true;
        notifyListeners();
      }, onError: _onError),
      missions.listen((m) {
        _missions = m;
        notifyListeners();
      }, onError: _onError),
      incidents.listen((i) {
        _incidents = i;
        notifyListeners();
      }, onError: _onError),
    ];
    phone?.then((p) {
      _phone = p;
      notifyListeners();
    }, onError: (_) {});
    _loadSeen();
  }

  /// From Firestore for [uid].
  factory DriverLiveData.firestore({
    required String uid,
    required FirebaseFirestore firestore,
    required Stream<List<Mission>> missions,
    required Stream<List<Incident>> incidents,
  }) => DriverLiveData(
    uid: uid,
    driver: firestore
        .collection('drivers')
        .doc(uid)
        .snapshots()
        .map((doc) => doc.data()),
    missions: missions,
    incidents: incidents,
    phone: firestore
        .collection('users')
        .doc(uid)
        .get()
        .then((doc) => doc.data()?['phone'] as String?),
  );

  final String uid;
  final DateTime Function() _clock;
  late final List<StreamSubscription<Object?>> _subs;

  Map<String, dynamic>? _driver;
  bool _driverLoaded = false;
  List<Mission> _missions = const [];
  List<Incident> _incidents = const [];
  String? _phone;
  String? _error;
  DateTime? _seenAt;

  Map<String, dynamic>? get driver => _driver;
  bool get loaded => _driverLoaded;
  List<Mission> get missions => _missions;
  List<Incident> get incidents => _incidents;
  String? get phone => _phone;
  String? get error => _error;

  DriverStats get stats => DriverStats.from(_missions, _incidents);

  List<DriverNotice> get notices => buildDriverNotices(
    driver: _driver,
    missions: _missions,
    incidents: _incidents,
    now: _clock(),
  );

  /// Notifications newer than the last visit of the page, plus every one
  /// that still needs an action.
  int get unread {
    final seen = _seenAt;
    return notices
        .where((n) => n.important || seen == null || n.time.isAfter(seen))
        .length;
  }

  String get _seenKey => 'driver_notices_seen_$uid';

  Future<void> _loadSeen() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_seenKey);
    _seenAt = raw == null ? null : DateTime.tryParse(raw);
    notifyListeners();
  }

  /// The driver opened the notifications page.
  Future<void> markSeen() async {
    _seenAt = _clock();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_seenKey, _seenAt!.toIso8601String());
  }

  void _onError(Object error) {
    debugPrint('Driver live data: $error');
    _error = error is FirebaseException
        ? (error.code == 'permission-denied'
              ? 'Lecture refusée par Firebase (règles Firestore).'
              : 'Données indisponibles (${error.code}).')
        : 'Données indisponibles.';
    _driverLoaded = true;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
