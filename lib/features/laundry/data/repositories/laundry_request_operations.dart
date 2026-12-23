part of 'laundry_repository.dart';

const _defaultServices = [
  LaundryServiceType(id: 'washing', fr: 'Lavage', en: 'Washing', ar: 'غسيل'),
  LaundryServiceType(id: 'ironing', fr: 'Repassage', en: 'Ironing', ar: 'كي'),
  LaundryServiceType(
    id: 'dry_cleaning',
    fr: 'Nettoyage à sec',
    en: 'Dry cleaning',
    ar: 'تنظيف جاف',
  ),
];

const _statusOrder = LaundryStatus.values;

extension LaundryRequestOperations on LaundryRepository {
  // ---------------------------------------------------------------- services

  Future<List<LaundryServiceType>> _services() async {
    final stored = {
      for (final row in (await _serviceDocs.get()).docs) row.id: row.data(),
    };
    return [
      for (final service in _defaultServices)
        if (stored[service.id]?['is_active'] != false) service,
      for (final entry in stored.entries)
        if (entry.value['is_active'] != false &&
            !_defaultServices.any((s) => s.id == entry.key))
          LaundryServiceType(
            id: entry.key,
            fr: entry.value['label_fr'] as String,
            en: entry.value['label_en'] as String,
            ar: entry.value['label_ar'] as String,
          ),
    ];
  }

  Future<List<LaundryServiceType>> getServices() =>
      _authorized(LaundryRepository._allRoles, (actor, role) => _services());

  LaundryTariff _readTariff(DocumentSnapshot<_Row> row) {
    final data = row.data()!;
    return LaundryTariff(
      rate: LaundryRate(
        id: row.id,
        serviceCode: data['service_id'] as String,
        basis: readBasis(data['pricing_basis'] as String),
        unitPriceMillimes: data['unit_price_millimes'] as int,
        validFrom: _date(data['valid_from']),
        validUntil: data['valid_until'] == null
            ? null
            : _date(data['valid_until']),
      ),
      estimatedMinutes: data['estimated_minutes'] as int?,
    );
  }

  Future<List<LaundryTariff>> _tariffs() async =>
      (await _tariffDocs.get()).docs.map(_readTariff).toList()
        ..sort((a, b) => b.rate.validFrom.compareTo(a.rate.validFrom));

  Future<List<LaundryTariff>> getTariffs() =>
      _authorized({LaundryRole.admin}, (actor, role) => _tariffs());

  /// Old tariffs are closed, never rewritten: saved quotes keep their history.
  Future<void> saveTariff({
    required String serviceId,
    required LaundryPricingBasis basis,
    required int unitPriceMillimes,
    int? estimatedMinutes,
  }) => _authorized({LaundryRole.admin}, (actor, role) async {
    if (unitPriceMillimes < 0 ||
        unitPriceMillimes > 9007199254740 ||
        (estimatedMinutes != null &&
            (estimatedMinutes <= 0 || estimatedMinutes > 525600))) {
      throw const LaundryException('Vérifiez le tarif et la durée.');
    }
    final service = (await _services())
        .where((s) => s.id == serviceId)
        .firstOrNull;
    if (service == null) throw const LaundryException('Service indisponible.');
    final now = _clock().toUtc();
    final batch = _db.batch();
    for (final tariff in await _tariffs()) {
      if (tariff.rate.serviceCode != serviceId ||
          tariff.rate.basis != basis ||
          tariff.rate.validUntil != null) {
        continue;
      }
      if (!now.isAfter(tariff.rate.validFrom)) {
        throw const LaundryException(
          'Ce tarif vient d’être enregistré. Réessayez.',
        );
      }
      batch.update(_tariffDocs.doc(tariff.rate.id), {
        'valid_until': Timestamp.fromDate(now),
      });
    }
    batch.set(_serviceDocs.doc(serviceId), {
      'label_fr': service.fr,
      'label_en': service.en,
      'label_ar': service.ar,
      'is_active': true,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    batch.set(_tariffDocs.doc(), {
      'service_id': serviceId,
      'pricing_basis': basisCode(basis),
      'unit_price_millimes': unitPriceMillimes,
      'estimated_minutes': estimatedMinutes,
      'valid_from': Timestamp.fromDate(now),
      'valid_until': null,
      'created_by': actor.id,
      'created_at': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  });

  // ----------------------------------------------------------------- reading

  /// The status dates kept on the request give the report its history without
  /// one extra read per event.
  List<LaundryStatusChange> _timeline(String id, _Row data) {
    final times =
        (data['status_times'] as Map? ?? const {}).entries
            .map((e) => (_statusOrder.byName(e.key as String), _date(e.value)))
            .toList()
          ..sort((a, b) {
            final time = a.$2.compareTo(b.$2);
            return time != 0 ? time : a.$1.index.compareTo(b.$1.index);
          });
    return [
      for (final (index, (status, at)) in times.indexed)
        LaundryStatusChange(
          id: '${id}_$index',
          laundryId: id,
          oldStatus: index == 0 ? null : times[index - 1].$1,
          newStatus: status,
          changedByUserId: null,
          changedAt: at,
        ),
    ];
  }

  LaundryDetails _readDetails(
    DocumentSnapshot<_Row> row, {
    _Row? pricing,
    _Row? payment,
    List<LaundryStatusChange>? history,
    Map<String, String> actorNames = const {},
  }) {
    final data = row.data()!;
    final confirmed = data['price_confirmed'] == true;
    final prices = pricing?['lines'] as Map? ?? const {};
    final createdAt = _date(data['created_at']);
    final due = data['treatment_due_at'] == null
        ? null
        : _date(data['treatment_due_at']);
    return LaundryDetails(
      item: LaundryItem(
        id: row.id,
        residentId: data['resident_id'] as String?,
        residentName: data['resident_name'] as String? ?? '',
        serviceType: data['service_type'] as String,
        status: _statusOrder.byName(data['status'] as String),
        price: confirmed ? (pricing?['total_millimes'] as int? ?? 0) / 1000 : 0,
        priceConfirmed: confirmed,
        createdAt: createdAt,
      ),
      lines: [
        for (final line in data['lines'] as List? ?? const [])
          LaundryLine.fromMap({
            ...Map<String, Object?>.from(line as Map),
            if (confirmed) ...?prices[line['id']] as Map?,
          }),
      ],
      // The server clock may be slightly ahead of the phone that chose it.
      dueAt: due != null && due.isBefore(createdAt) ? createdAt : due,
      urgency: data['urgency'] == 'urgent'
          ? LaundryUrgency.urgent
          : LaundryUrgency.normal,
      revision: data['revision'] as int? ?? 0,
      history: history ?? _timeline(row.id, data),
      actorNames: actorNames,
      paymentState: payment?['state'] as String?,
      rewardRequested: data['reward_requested'] == true,
      rewardUsed: data['reward_used'] == true,
      deliveredByQr: data['delivery_proof'] == 'qr',
    );
  }

  Future<Map<String, _Row>> _byId(Query<_Row> query) async => {
    for (final row in (await query.get()).docs) row.id: row.data(),
  };

  static bool _seesPrices(LaundryRole role) =>
      role == LaundryRole.admin || role == LaundryRole.pressing;

  Query<_Row>? _visiblePayments(LaundryAccount actor, LaundryRole role) =>
      switch (role) {
        LaundryRole.admin => _payments,
        LaundryRole.resident => _payments.where(
          'resident_id',
          isEqualTo: actor.id,
        ),
        _ => null,
      };

  Future<LaundryReport> getReport({DateTime? evaluatedAt}) =>
      _authorized(LaundryRepository._allRoles, (actor, role) async {
        final paymentQuery = _visiblePayments(actor, role);
        final (rows, pricing, payments, services, ratings) = await (
          _visibleItems(actor, role).get(),
          _seesPrices(role) ? _byId(_pricing) : Future.value(<String, _Row>{}),
          paymentQuery == null
              ? Future.value(<String, _Row>{})
              : _byId(paymentQuery),
          _services(),
          _visibleRatings(actor, role),
        ).wait;
        final details =
            [
              for (final row in rows.docs)
                _readDetails(
                  row,
                  pricing: pricing[row.id],
                  payment: payments[row.id],
                ),
            ]..sort((a, b) {
              final date = b.item.createdAt.compareTo(a.item.createdAt);
              return date != 0 ? date : b.item.id.compareTo(a.item.id);
            });
        // A phone clock running late must not make a new request "future".
        var now = (evaluatedAt ?? _clock()).toUtc();
        for (final request in details) {
          for (final at in [
            request.item.createdAt,
            ...request.history.map((h) => h.changedAt),
          ]) {
            if (at.isAfter(now)) now = at;
          }
        }
        final history = {for (final d in details) d.item.id: d.history};
        final workloads = details.map((d) => d.workload(now)).toList();
        final names = {for (final s in services) s.id: s.fr};
        return LaundryReport(
          workloads: workloads,
          details: {for (final d in details) d.item.id: d},
          history: history,
          priorities: const PlanningService().prioritize(workloads, now: now),
          statistics: const LaundryStatisticsService().summarize(
            workloads,
            now: now,
            historyByLaundryId: history,
            servicesByLaundryId: {
              for (final d in details.where((d) => d.lines.isNotEmpty))
                d.item.id: d.lines
                    .map((l) => names[l.serviceId] ?? l.serviceId)
                    .toList(),
            },
            includeFinancials: role == LaundryRole.admin,
          ),
          evaluatedAt: now,
          ratings: ratings,
        );
      });

  Future<LaundryDetails> getDetails(String id) =>
      _authorized(LaundryRepository._allRoles, (actor, role) async {
        final row = await _items.doc(id).get();
        if (!row.exists) {
          throw const LaundryException('Cette demande n’existe plus.');
        }
        var events = _events
            .where('event_type', isEqualTo: 'laundry_status')
            .where('laundry_id', isEqualTo: id);
        if (role == LaundryRole.resident) {
          events = events.where('resident_id', isEqualTo: actor.id);
        }
        final eventRows = (await events.get()).docs
          ..sort(
            (a, b) => (a.data()['revision'] as int).compareTo(
              b.data()['revision'] as int,
            ),
          );
        return _readDetails(
          row,
          pricing: _seesPrices(role)
              ? (await _pricing.doc(id).get()).data()
              : null,
          payment: _visiblePayments(actor, role) == null
              ? null
              : (await _payments.doc(id).get()).data(),
          history: [
            for (final event in eventRows)
              LaundryStatusChange(
                id: event.id,
                laundryId: id,
                oldStatus: event.data()['old_status'] == null
                    ? null
                    : _statusOrder.byName(event.data()['old_status'] as String),
                newStatus: _statusOrder.byName(
                  event.data()['new_status'] as String,
                ),
                changedByUserId: event.data()['actor_id'] as String?,
                changedAt: _date(event.data()['created_at']),
              ),
          ],
          actorNames: {
            for (final event in eventRows)
              event.data()['actor_id'] as String:
                  event.data()['actor_name'] as String? ?? '',
          },
        );
      });

  // ----------------------------------------------------------------- pricing

  /// Prices typed in a draft are ignored: saved tariffs are the only source.
  /// Residents cannot read tariffs, so their requests wait for confirmation.
  Future<LaundryDetails> _calculate(LaundryDetails draft, DateTime now) async {
    final role = laundryRoleFromUserRole((await _account()).role);
    final services = await _services();
    final tariffs = role == LaundryRole.admin
        ? await _tariffs()
        : const <LaundryTariff>[];
    if (draft.lines.isEmpty ||
        draft.lines.length > 100 ||
        draft.lines.map((l) => l.id).toSet().length != draft.lines.length) {
      throw const LaundryException('Ajoutez entre 1 et 100 lots distincts.');
    }
    final lines = <LaundryLine>[];
    var total = 0;
    var complete = true;
    for (final line in draft.lines) {
      if (line.id.trim().isEmpty ||
          line.garment.trim().isEmpty ||
          line.garment.length > 120 ||
          line.quantity <= 0 ||
          line.quantity > 100000 ||
          (line.weightGrams != null &&
              (line.weightGrams! <= 0 || line.weightGrams! > 100000000)) ||
          line.instructions.length > 2000 ||
          !services.any((s) => s.id == line.serviceId)) {
        throw const LaundryException(
          'Vérifiez les articles, les quantités et les poids.',
        );
      }
      final quote = const PricingService().calculate(
        serviceCode: line.serviceId,
        basis: line.basis,
        rates: tariffs.map((t) => t.rate),
        now: now,
        quantity: line.quantity,
        weightGrams: line.weightGrams,
      );
      complete = complete && quote.canCalculate;
      total += quote.totalMillimes ?? 0;
      if (total > 9007199254740991) {
        throw const LaundryException('Montant trop élevé.');
      }
      String? optional(String? value) {
        final trimmed = value?.trim();
        return trimmed == null || trimmed.isEmpty ? null : trimmed;
      }

      lines.add(
        LaundryLine(
          id: line.id,
          garment: line.garment.trim(),
          serviceId: line.serviceId,
          quantity: line.quantity,
          basis: line.basis,
          weightGrams: line.weightGrams,
          instructions: line.instructions.trim(),
          careFinish: optional(line.careFinish),
          fragrance: optional(line.fragrance),
          careProgram: optional(line.careProgram),
          lockerCode: optional(line.lockerCode),
          tariffId: quote.rateId,
          unitPriceMillimes: quote.unitPriceMillimes,
          totalMillimes: quote.totalMillimes,
          estimatedMinutes: tariffs
              .where((t) => t.rate.id == quote.rateId)
              .firstOrNull
              ?.estimatedMinutes,
        ),
      );
    }
    return LaundryDetails(
      item: draft.item.copyWith(
        serviceType: lines
            .map((l) => services.singleWhere((s) => s.id == l.serviceId).fr)
            .toSet()
            .join(' + '),
        price: complete ? total / 1000 : 0,
        priceConfirmed: complete,
      ),
      lines: lines,
      dueAt: draft.dueAt,
      urgency: draft.urgency,
      revision: draft.revision,
    );
  }

  Future<LaundryDetails> previewRequest(LaundryDetails draft) => _authorized({
    LaundryRole.admin,
  }, (actor, role) => _calculate(draft, _clock().toUtc()));

  /// Prices a resident's request with the current tariffs.
  Future<void> confirmPrice(String id) => _authorized({LaundryRole.admin}, (
    actor,
    role,
  ) async {
    final details = await getDetails(id);
    if (!(await _calculate(details, _clock().toUtc())).item.priceConfirmed) {
      throw const LaundryException(
        'Devis incomplet : vérifiez les tarifs et les poids.',
      );
    }
    await saveRequest(details);
  });

  // ----------------------------------------------------------------- writing

  static _Row _lineRow(LaundryLine line) => {
    'id': line.id,
    'garment_type': line.garment,
    'service_id': line.serviceId,
    'quantity': line.quantity,
    'weight_grams': line.weightGrams,
    'instructions': line.instructions,
    'care_finish': line.careFinish,
    'fragrance': line.fragrance,
    'care_program': line.careProgram,
    'locker_code': line.lockerCode,
    'pricing_basis': basisCode(line.basis),
    'estimated_minutes': line.estimatedMinutes,
  };

  /// What the customer handed over, without prices or estimated duration.
  static String _signature(LaundryLine line) =>
      jsonEncode(_lineRow(line)..remove('estimated_minutes'));

  Future<void> saveRequest(
    LaundryDetails draft,
  ) => _authorized({LaundryRole.admin, LaundryRole.resident}, (
    actor,
    role,
  ) async {
    final admin = role == LaundryRole.admin;
    final id = draft.item.id;
    if (id.trim().isEmpty || id.contains('/')) {
      throw const LaundryException('Vérifiez les informations de la demande.');
    }
    final now = _clock().toUtc();
    final calculated = await _calculate(draft, now);
    String? residentName;
    if (!admin) {
      if (draft.item.residentId != actor.id ||
          draft.item.status != LaundryStatus.deposited) {
        throw const LaundryException('Opération non autorisée.');
      }
      residentName = actor.name;
    } else if (draft.item.residentId != null) {
      final profile = (await _profiles.doc(draft.item.residentId).get()).data();
      if (profile != null &&
          laundryRoleFromUserRole(profile['role'] as String) ==
              LaundryRole.resident) {
        residentName = profile['name'] as String;
      }
    }
    final ref = _items.doc(id);
    final eventId = await _db.runTransaction<String?>((tx) async {
      final row = await tx.get(ref);
      final paid = row.exists && (await tx.get(_payments.doc(id))).exists;
      final current = row.exists ? _readDetails(row) : null;
      if ((current?.revision ?? 0) != draft.revision) {
        throw const LaundryException(
          'La demande a changé. Actualisez avant de modifier.',
        );
      }
      if (!admin &&
          current != null &&
          (current.item.residentId != actor.id ||
              current.item.status != LaundryStatus.deposited)) {
        throw const LaundryException(
          'Seules vos demandes déposées peuvent être modifiées ou supprimées.',
        );
      }
      final residentId = draft.item.residentId ?? current?.item.residentId;
      if (residentId == null ||
          (residentName == null && residentId != current?.item.residentId)) {
        throw const LaundryException(
          'Sélectionnez un compte résident existant.',
        );
      }
      if (draft.dueAt != null &&
          draft.dueAt!.isBefore(current?.item.createdAt ?? now)) {
        throw const LaundryException(
          'L’échéance doit suivre la création de la demande.',
        );
      }
      final sameLines =
          current != null &&
          jsonEncode(current.lines.map(_signature).toList()) ==
              jsonEncode(calculated.lines.map(_signature).toList());
      final started =
          current != null && current.item.status != LaundryStatus.deposited;
      if (started && !sameLines) {
        throw const LaundryException(
          'Les articles pris en charge ne peuvent plus être modifiés.',
        );
      }
      if (paid && !sameLines) {
        throw const LaundryException(
          'Un paiement est lié à cette demande : ses articles sont verrouillés.',
        );
      }
      // A confirmed price is a promise: only changed articles reprice it.
      final keepPrice = sameLines && current.item.priceConfirmed;
      final status = draft.item.status;
      final statusChanged = current?.item.status != status;
      final revision = draft.revision + 1;
      final previous = {
        for (final line in current?.lines ?? const <LaundryLine>[])
          line.id: _signature(line),
      };
      final sorting =
          Map<String, dynamic>.from(row.data()?['sorting'] as Map? ?? const {})
            ..removeWhere(
              (lineId, _) => !calculated.lines.any(
                (l) => l.id == lineId && previous[l.id] == _signature(l),
              ),
            );
      final data = <String, dynamic>{
        'service_type': calculated.item.serviceType,
        if (!keepPrice) 'lines': calculated.lines.map(_lineRow).toList(),
        if (!keepPrice)
          'price_confirmed': admin && calculated.item.priceConfirmed,
        // Changed articles must be accepted again before they are free.
        if (!keepPrice) 'reward_used': false,
        'sorting': sorting,
        'urgency': draft.urgency.name,
        'treatment_due_at': draft.dueAt == null
            ? null
            : Timestamp.fromDate(draft.dueAt!),
        'revision': revision,
        'updated_at': FieldValue.serverTimestamp(),
      };
      if (current == null) {
        tx.set(ref, {
          ...data,
          'resident_id': residentId,
          'resident_name': residentName,
          'status': status.name,
          'status_times': {status.name: FieldValue.serverTimestamp()},
          'has_complaint': false,
          'created_at': FieldValue.serverTimestamp(),
        });
      } else {
        tx.update(ref, {
          ...data,
          if (residentId != current.item.residentId) ...{
            'resident_id': residentId,
            'resident_name': residentName,
          },
          if (statusChanged) ..._statusFields(status),
        });
      }
      if (admin && !keepPrice && calculated.item.priceConfirmed) {
        tx.set(_pricing.doc(id), {
          'resident_id': residentId,
          'total_millimes': calculated.lines.fold<int>(
            0,
            (total, line) => total + line.totalMillimes!,
          ),
          'lines': {
            for (final line in calculated.lines)
              line.id: {
                'pricing_rule_id': line.tariffId,
                'unit_price_millimes': line.unitPriceMillimes,
                'total_millimes': line.totalMillimes,
              },
          },
          'confirmed_by': actor.id,
          'confirmed_at': FieldValue.serverTimestamp(),
        });
      }
      if (!statusChanged) return null;
      _addEvent(
        tx,
        type: 'laundry_status',
        sourceId: id,
        laundryId: id,
        residentId: residentId,
        oldStatus: current?.item.status.name,
        newStatus: status.name,
        actor: actor,
        revision: revision,
      );
      return '${id}_$revision';
    });
    if (eventId != null) _notify(eventId);
  });

  /// Later steps are cleared so a corrected status never keeps false dates.
  static _Row _statusFields(LaundryStatus status) => {
    'status': status.name,
    'status_times.${status.name}': FieldValue.serverTimestamp(),
    for (final later in _statusOrder.where((s) => s.index > status.index))
      'status_times.${later.name}': FieldValue.delete(),
  };

  Future<void> transitionStatus(
    String id, {
    required LaundryStatus expectedStatus,
    required LaundryStatus newStatus,
    LaundryPassCode? pass,
  }) => _authorized({LaundryRole.pressing, LaundryRole.driver}, (
    actor,
    role,
  ) async {
    final allowed = role == LaundryRole.pressing
        ? (expectedStatus == LaundryStatus.deposited &&
                  newStatus == LaundryStatus.processing) ||
              (expectedStatus == LaundryStatus.processing &&
                  newStatus == LaundryStatus.ready)
        : expectedStatus == LaundryStatus.ready &&
              newStatus == LaundryStatus.delivered;
    if (!allowed) {
      throw const LaundryException('Transition non autorisée pour ce rôle.');
    }
    if (pass != null && pass.laundryId != id) {
      throw const LaundryException(
        'Ce QR code ne correspond pas à cette demande.',
      );
    }
    final revision = await _db.runTransaction<int>((tx) async {
      final row = await tx.get(_items.doc(id));
      if (!row.exists) {
        throw const LaundryException('Cette demande n’existe plus.');
      }
      final data = row.data()!;
      if (data['status'] != expectedStatus.name) {
        throw const LaundryException(
          'Le statut a changé. Actualisez les demandes.',
        );
      }
      final next = (data['revision'] as int) + 1;
      tx.update(row.reference, {
        'status': newStatus.name,
        'status_times.${newStatus.name}': FieldValue.serverTimestamp(),
        // The security rules compare the scanned code with the secret one.
        if (role == LaundryRole.driver)
          'delivery_proof': pass == null ? 'manual' : 'qr',
        if (pass != null) 'delivery_code': pass.code,
        'revision': next,
        'updated_at': FieldValue.serverTimestamp(),
      });
      _addEvent(
        tx,
        type: 'laundry_status',
        sourceId: id,
        laundryId: id,
        residentId: data['resident_id'] as String,
        oldStatus: expectedStatus.name,
        newStatus: newStatus.name,
        actor: actor,
        revision: next,
      );
      return next;
    });
    _notify('${id}_$revision');
  });

  /// Administrators delete any request; residents only their own deposits.
  Future<void> deleteRequest(
    String id,
  ) => _authorized({LaundryRole.admin, LaundryRole.resident}, (
    actor,
    role,
  ) async {
    var events = _events.where('laundry_id', isEqualTo: id);
    if (role == LaundryRole.resident) {
      events = events.where('resident_id', isEqualTo: actor.id);
    }
    final eventRows = (await events.get()).docs;
    await _db.runTransaction((tx) async {
      final row = await tx.get(_items.doc(id));
      if (!row.exists) {
        throw const LaundryException('Cette demande n’existe plus.');
      }
      final payment = await tx.get(_payments.doc(id));
      final data = row.data()!;
      if (role == LaundryRole.resident &&
          (data['resident_id'] != actor.id ||
              data['status'] != LaundryStatus.deposited.name)) {
        throw const LaundryException(
          'Seules vos demandes déposées peuvent être modifiées ou supprimées.',
        );
      }
      if (data['has_complaint'] == true) {
        throw const LaundryException(
          'Cette demande doit être conservée : une réclamation y est liée.',
        );
      }
      if (payment.exists) {
        throw const LaundryException(
          'Un paiement est lié à cette demande : ses articles sont verrouillés.',
        );
      }
      for (final event in eventRows) {
        tx.delete(event.reference);
      }
      tx
        ..delete(_pricing.doc(id))
        ..delete(_passes.doc(id))
        ..delete(row.reference);
    });
  });
}
