import 'package:cloud_firestore/cloud_firestore.dart';

/// Collecte: take dirty laundry from a locker. Livraison: drop clean
/// laundry into a locker.
enum MissionType {
  collecte('collecte', 'Collecte'),
  livraison('livraison', 'Livraison');

  const MissionType(this.id, this.label);

  /// Value stored in Firestore.
  final String id;
  final String label;

  static MissionType fromId(Object? id) =>
      values.firstWhere((t) => t.id == id, orElse: () => MissionType.collecte);
}

/// Life cycle of a mission. Stored as the [id] in Firestore.
enum MissionStatus {
  assignee('assignee', 'Assignée'),
  acceptee('acceptee', 'Acceptée'),
  enRoute('en_route', 'En route'),
  arrivee('arrivee', 'Arrivée'),
  terminee('terminee', 'Terminée'),
  annulee('annulee', 'Annulée');

  const MissionStatus(this.id, this.label);

  final String id;
  final String label;

  static MissionStatus fromId(Object? id) => values.firstWhere(
    (s) => s.id == id,
    orElse: () => MissionStatus.assignee,
  );

  /// No change after a mission is finished or cancelled.
  bool get isFinal => this == terminee || this == annulee;

  /// Allowed next steps: forward one step at a time, or cancel before
  /// the end. Same rule as in firestore.rules.
  bool canMoveTo(MissionStatus next) {
    if (isFinal || next == this) return false;
    if (next == annulee) return true;
    return next.index == index + 1;
  }
}

enum MissionPriority {
  normale('normale', 'Normale'),
  haute('haute', 'Haute'),
  urgente('urgente', 'Urgente');

  const MissionPriority(this.id, this.label);

  final String id;
  final String label;

  static MissionPriority fromId(Object? id) => values.firstWhere(
    (p) => p.id == id,
    orElse: () => MissionPriority.normale,
  );
}

/// A collect or delivery task for one driver, stored in `missions/{id}`.
class Mission {
  const Mission({
    required this.id,
    required this.driverId,
    required this.type,
    required this.status,
    required this.lockerId,
    required this.residenceId,
    required this.residentName,
    required this.apartment,
    required this.timeWindowStart,
    required this.timeWindowEnd,
    this.priority = MissionPriority.normale,
    this.createdAt,
    this.acceptedAt,
    this.startedAt,
    this.arrivedAt,
    this.completedAt,
    this.cancelledAt,
    this.cancelReason,
    this.latitude,
    this.longitude,
    this.residenceName,
    this.residenceAddress,
    this.lockerLocation,
    this.laundryName,
    this.laundryAddress,
    this.laundryLatitude,
    this.laundryLongitude,
    this.isTest = false,
  });

  final String id;
  final String driverId;
  final MissionType type;
  final MissionStatus status;
  final String lockerId;
  final String residenceId;
  final String residentName;
  final String apartment;
  final DateTime timeWindowStart;
  final DateTime timeWindowEnd;
  final MissionPriority priority;

  /// Null until the server has written its timestamp.
  final DateTime? createdAt;

  /// Set when the driver accepts (acceptee).
  final DateTime? acceptedAt;

  /// Set when the driver leaves (status en_route).
  final DateTime? startedAt;

  /// Set when the driver reaches the locker (arrivee).
  final DateTime? arrivedAt;

  /// Set when the mission ends (terminee).
  final DateTime? completedAt;

  /// Set when the mission is cancelled (annulee), with its reason.
  final DateTime? cancelledAt;
  final String? cancelReason;

  /// When the mission reached [status], or null if it has not.
  DateTime? timeOf(MissionStatus status) => switch (status) {
    MissionStatus.assignee => createdAt,
    MissionStatus.acceptee => acceptedAt,
    MissionStatus.enRoute => startedAt,
    MissionStatus.arrivee => arrivedAt,
    MissionStatus.terminee => completedAt,
    MissionStatus.annulee => cancelledAt,
  };

  /// Firestore field of the timestamp written when reaching [status].
  static String? timestampField(MissionStatus status) => switch (status) {
    MissionStatus.assignee => null,
    MissionStatus.acceptee => 'accepted_at',
    MissionStatus.enRoute => 'started_at',
    MissionStatus.arrivee => 'arrived_at',
    MissionStatus.terminee => 'completed_at',
    MissionStatus.annulee => 'cancelled_at',
  };

  /// Where the mission happens (the locker), from the `location`
  /// GeoPoint; null when unknown.
  final double? latitude;
  final double? longitude;

  bool get hasLocation => latitude != null && longitude != null;

  /// Residence of the locker, e.g. « Résidence Les Jasmins », and its
  /// address; where in the building the locker is (« Hall bloc B »).
  final String? residenceName;
  final String? residenceAddress;
  final String? lockerLocation;

  /// Laundry company where a collect ends and a delivery starts, from the
  /// `laundry` map: name, address and `location` GeoPoint.
  final String? laundryName;
  final String? laundryAddress;
  final double? laundryLatitude;
  final double? laundryLongitude;

  bool get hasLaundry => laundryLatitude != null && laundryLongitude != null;

  /// Created by the debug screen, not by dispatch.
  final bool isTest;

  factory Mission.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      Mission.fromMap(doc.id, doc.data() ?? const {});

  factory Mission.fromMap(String id, Map<String, dynamic> data) {
    final laundry = data['laundry'] is Map
        ? Map<String, dynamic>.from(data['laundry'] as Map)
        : const <String, dynamic>{};
    return Mission(
      id: id,
      driverId: data['driver_id'] as String? ?? '',
      type: MissionType.fromId(data['type']),
      status: MissionStatus.fromId(data['status']),
      lockerId: data['locker_id'] as String? ?? '',
      residenceId: data['residence_id'] as String? ?? '',
      residentName: data['resident_name'] as String? ?? '',
      apartment: data['apartment'] as String? ?? '',
      timeWindowStart: _date(data['time_window_start']) ?? DateTime(1970),
      timeWindowEnd: _date(data['time_window_end']) ?? DateTime(1970),
      priority: MissionPriority.fromId(data['priority']),
      createdAt: _date(data['created_at']),
      acceptedAt: _date(data['accepted_at']),
      startedAt: _date(data['started_at']),
      arrivedAt: _date(data['arrived_at']),
      completedAt: _date(data['completed_at']),
      cancelledAt: _date(data['cancelled_at']),
      cancelReason: data['cancel_reason'] as String?,
      latitude: (data['location'] as GeoPoint?)?.latitude,
      longitude: (data['location'] as GeoPoint?)?.longitude,
      residenceName: _text(data['residence_name']),
      residenceAddress: _text(data['residence_address']),
      lockerLocation: _text(data['locker_location']),
      laundryName: _text(laundry['name']),
      laundryAddress: _text(laundry['address']),
      laundryLatitude: (laundry['location'] as GeoPoint?)?.latitude,
      laundryLongitude: (laundry['location'] as GeoPoint?)?.longitude,
      isTest: data['is_test'] == true,
    );
  }

  /// Firestore fields. `created_at` is set by the server on creation.
  Map<String, dynamic> toMap() => {
    'driver_id': driverId,
    'type': type.id,
    'status': status.id,
    'locker_id': lockerId,
    'residence_id': residenceId,
    'resident_name': residentName,
    'apartment': apartment,
    'time_window_start': Timestamp.fromDate(timeWindowStart),
    'time_window_end': Timestamp.fromDate(timeWindowEnd),
    'priority': priority.id,
    'created_at': createdAt == null
        ? FieldValue.serverTimestamp()
        : Timestamp.fromDate(createdAt!),
    'accepted_at': _ts(acceptedAt),
    'started_at': _ts(startedAt),
    'arrived_at': _ts(arrivedAt),
    'completed_at': _ts(completedAt),
    'cancelled_at': _ts(cancelledAt),
    'cancel_reason': cancelReason,
    'location': hasLocation ? GeoPoint(latitude!, longitude!) : null,
    'residence_name': residenceName,
    'residence_address': residenceAddress,
    'locker_location': lockerLocation,
    if (laundryName != null || hasLaundry)
      'laundry': {
        'name': laundryName,
        'address': laundryAddress,
        'location': hasLaundry
            ? GeoPoint(laundryLatitude!, laundryLongitude!)
            : null,
      },
    if (isTest) 'is_test': true,
  };

  Mission copyWith({MissionStatus? status}) => Mission(
    id: id,
    driverId: driverId,
    type: type,
    status: status ?? this.status,
    lockerId: lockerId,
    residenceId: residenceId,
    residentName: residentName,
    apartment: apartment,
    timeWindowStart: timeWindowStart,
    timeWindowEnd: timeWindowEnd,
    priority: priority,
    createdAt: createdAt,
    acceptedAt: acceptedAt,
    startedAt: startedAt,
    arrivedAt: arrivedAt,
    completedAt: completedAt,
    cancelledAt: cancelledAt,
    cancelReason: cancelReason,
    latitude: latitude,
    longitude: longitude,
    residenceName: residenceName,
    residenceAddress: residenceAddress,
    lockerLocation: lockerLocation,
    laundryName: laundryName,
    laundryAddress: laundryAddress,
    laundryLatitude: laundryLatitude,
    laundryLongitude: laundryLongitude,
    isTest: isTest,
  );

  static String? _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  static Timestamp? _ts(DateTime? date) =>
      date == null ? null : Timestamp.fromDate(date);

  static DateTime? _date(Object? value) => switch (value) {
    Timestamp t => t.toDate(),
    DateTime d => d,
    String s => DateTime.tryParse(s),
    _ => null,
  };
}
