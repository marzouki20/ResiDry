part of 'laundry_repository.dart';

extension LaundrySortingOperations on LaundryRepository {
  Future<LaundrySortingData> getSortingData() => _authorized(
    {LaundryRole.admin, LaundryRole.pressing},
    (actor, role) async {
      final requests =
          (await _items.where('status', isEqualTo: 'deposited').get()).docs
            ..sort((a, b) => a.id.compareTo(b.id));
      final lots = <LaundrySortingLot>[];
      final revisions = <String, int>{};
      final withoutLots = <String>[];
      for (final request in requests) {
        final details = _readDetails(request);
        final sorting = request.data()['sorting'] as Map? ?? const {};
        revisions[request.id] = details.revision;
        if (details.lines.isEmpty) withoutLots.add(request.id);
        for (final line in details.lines) {
          final profile = sorting[line.id] as Map?;
          lots.add(
            LaundrySortingLot(
              requestId: request.id,
              lineId: line.id,
              garment: line.garment,
              serviceId: line.serviceId,
              status: LaundryStatus.deposited,
              quantity: line.quantity,
              weightGrams: line.weightGrams,
              instructions: line.instructions,
              profile: readSortingProfile(
                Map<String, Object?>.from(profile ?? const {}),
                verifiedAt: profile == null
                    ? null
                    : _date(profile['verified_at']),
              ),
            ),
          );
        }
      }
      return LaundrySortingData(
        lots: lots,
        revisions: revisions,
        requestsWithoutLots: withoutLots,
        plan: const SortingService().propose(lots, now: _clock().toUtc()),
      );
    },
  );

  /// The caller supplies observations, never the identity/date of the verifier.
  Future<void> saveSortingProfile({
    required String requestId,
    required String lineId,
    required int expectedRevision,
    required LaundrySortingProfile profile,
  }) => _authorized({LaundryRole.admin, LaundryRole.pressing}, (
    actor,
    role,
  ) async {
    if (profile.maxTemperatureC != null &&
        (profile.maxTemperatureC! < 1 || profile.maxTemperatureC! > 95)) {
      throw const LaundryException(
        'Vérifiez la température indiquée sur l’étiquette.',
      );
    }
    await _db.runTransaction((tx) async {
      final row = await tx.get(_items.doc(requestId));
      final details = row.exists ? _readDetails(row) : null;
      if (details == null ||
          details.item.status != LaundryStatus.deposited ||
          details.revision != expectedRevision) {
        throw const LaundryException(
          'La demande a changé. Actualisez avant de modifier.',
        );
      }
      if (!details.lines.any(
        (l) => l.id == lineId && l.serviceId == 'washing',
      )) {
        throw const LaundryException('Service indisponible.');
      }
      tx.update(row.reference, {
        'sorting': {
          ...?row.data()!['sorting'] as Map<String, dynamic>?,
          lineId: {
            'color': profile.color?.name,
            'fabric': profile.fabric?.name,
            'cycle': profile.cycle?.name,
            'max_temperature_c': profile.maxTemperatureC,
            'dye_transfer_risk': profile.dyeTransferRisk.name,
            'wash_separately': profile.washSeparately,
            'verified_by': actor.id,
            'verified_at': Timestamp.fromDate(_clock().toUtc()),
          },
        },
        'revision': expectedRevision + 1,
        'updated_at': FieldValue.serverTimestamp(),
      });
    });
  });
}
