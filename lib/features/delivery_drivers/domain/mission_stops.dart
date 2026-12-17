import '../models/mission.dart';

/// Where a stop is: the residence locker or the laundry company.
enum StopKind { residence, laundry }

/// One place the driver goes to during a mission.
class MissionStop {
  const MissionStop({
    required this.kind,
    required this.action,
    required this.title,
    this.address,
    this.detail,
    this.latitude,
    this.longitude,
  });

  final StopKind kind;

  /// « Récupérer à » or « Déposer à ».
  final String action;

  /// Residence or laundry name.
  final String title;
  final String? address;

  /// Extra hint, e.g. the locker and where it is in the building.
  final String? detail;
  final double? latitude;
  final double? longitude;

  bool get canNavigate => latitude != null && longitude != null;
}

extension MissionStops on Mission {
  MissionStop get residenceStop => MissionStop(
    kind: StopKind.residence,
    action: type == MissionType.collecte ? 'Récupérer à' : 'Déposer à',
    title: residenceName ?? 'Résidence $residenceId',
    address: residenceAddress,
    detail: ['Casier $lockerId', ?lockerLocation].join(' · '),
    latitude: latitude,
    longitude: longitude,
  );

  MissionStop? get laundryStop => laundryName == null && !hasLaundry
      ? null
      : MissionStop(
          kind: StopKind.laundry,
          action: type == MissionType.collecte ? 'Déposer à' : 'Récupérer à',
          title: laundryName ?? 'Société de lavage',
          address: laundryAddress,
          detail: type == MissionType.collecte
              ? 'Remettre le linge sale'
              : 'Prendre le linge propre',
          latitude: laundryLatitude,
          longitude: laundryLongitude,
        );

  /// Stops in the order the driver visits them: a collect goes from the
  /// residence to the laundry, a delivery from the laundry to the
  /// residence.
  List<MissionStop> get stops {
    final laundry = laundryStop;
    if (laundry == null) return [residenceStop];
    return type == MissionType.collecte
        ? [residenceStop, laundry]
        : [laundry, residenceStop];
  }

  /// Where the GPS should take the driver now, or null when the mission
  /// is over.
  ///
  /// The `arrivee` step is the locker. A collect goes to the locker, then
  /// to the laundry once there. A delivery picks up at the laundry until
  /// the driver leaves (`en_route`), then goes to the locker.
  MissionStop? get currentStop {
    if (status.isFinal) return null;
    final laundry = laundryStop;
    if (laundry == null) return residenceStop;
    if (type == MissionType.collecte) {
      return status == MissionStatus.arrivee ? laundry : residenceStop;
    }
    return status.index < MissionStatus.enRoute.index ? laundry : residenceStop;
  }
}
