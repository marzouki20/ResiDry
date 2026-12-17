import 'package:flutter/foundation.dart';

import 'ai_assistant_service.dart';

/// The optimized tour of the day, kept while the app runs so the map and
/// the GPS follow it after leaving the screen.
class TourPlanStore {
  TourPlanStore._();

  static final TourPlanStore instance = TourPlanStore._();

  final ValueNotifier<TourPlan?> _plan = ValueNotifier(null);
  String? _key;

  ValueListenable<TourPlan?> get listenable => _plan;

  static String _keyOf(String uid, DateTime day) =>
      '$uid-${day.year}-${day.month}-${day.day}';

  /// The plan of [uid] for [day], or null (a plan from another day or
  /// driver is dropped).
  TourPlan? planFor(String uid, DateTime day) =>
      _key == _keyOf(uid, day) ? _plan.value : null;

  void save(String uid, TourPlan plan) {
    _key = _keyOf(uid, plan.createdAt);
    _plan.value = plan;
  }

  void clear() {
    _key = null;
    _plan.value = null;
  }
}
