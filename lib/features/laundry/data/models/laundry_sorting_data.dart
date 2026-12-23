import '../../domain/models/laundry_sorting.dart';

LaundrySortingProfile readSortingProfile(
  Map<String, Object?> row, {
  DateTime? verifiedAt,
}) {
  T? read<T extends Enum>(List<T> values, String key) =>
      row[key] == null ? null : values.byName(row[key] as String);
  return LaundrySortingProfile(
    color: read(LaundryColorFamily.values, 'color'),
    fabric: read(LaundryFabric.values, 'fabric'),
    cycle: read(LaundryWashCycle.values, 'cycle'),
    maxTemperatureC: row['max_temperature_c'] as int?,
    dyeTransferRisk:
        read(LaundryDyeTransferRisk.values, 'dye_transfer_risk') ??
        LaundryDyeTransferRisk.unknown,
    washSeparately: row['wash_separately'] as bool?,
    verifiedByUserId: row['verified_by'] as String?,
    verifiedAt: verifiedAt,
  );
}

/// One authorized snapshot, including the revisions used to reject stale edits.
class LaundrySortingData {
  LaundrySortingData({
    required Iterable<LaundrySortingLot> lots,
    required this.plan,
    required Map<String, int> revisions,
    required Iterable<String> requestsWithoutLots,
  }) : lots = List.unmodifiable(lots),
       revisions = Map.unmodifiable(revisions),
       requestsWithoutLots = List.unmodifiable(requestsWithoutLots);
  final List<LaundrySortingLot> lots;
  final LaundrySortingPlan plan;
  final Map<String, int> revisions;
  final List<String> requestsWithoutLots;
}
