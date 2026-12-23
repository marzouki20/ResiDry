part of 'laundry_repository.dart';

extension LaundryComplaintOperations on LaundryRepository {
  LaundryComplaint _readComplaint(DocumentSnapshot<_Row> row) {
    final data = row.data()!;
    return LaundryComplaint(
      id: row.id,
      laundryId: data['laundry_id'] as String,
      residentId: data['resident_id'] as String,
      lineId: data['line_id'] as String?,
      garmentSnapshot: data['garment_snapshot'] as String?,
      reason: ComplaintReason.values.byName(data['reason'] as String),
      description: data['description'] as String,
      status: ComplaintStatus.values.byName(data['status'] as String),
      decisionReason: data['decision_reason'] as String?,
      createdAt: _date(data['created_at']),
      updatedAt: _date(data['updated_at']),
      revision: data['revision'] as int,
      residentSeenRevision: data['resident_seen_revision'] as int,
    );
  }

  Query<_Row> _scoped(
    Query<_Row> query,
    LaundryAccount actor,
    LaundryRole role,
  ) => role == LaundryRole.admin
      ? query
      : query.where('resident_id', isEqualTo: actor.id);

  Future<ComplaintInbox> getComplaintInbox({String? laundryId}) => _authorized(
    {LaundryRole.resident, LaundryRole.admin},
    (actor, role) async {
      Query<_Row> query = _scoped(_complaints, actor, role);
      if (laundryId != null) {
        query = query.where('laundry_id', isEqualTo: laundryId);
      }
      final rows = (await query.get()).docs;
      return ComplaintInbox(
        role: role,
        complaints: rows.map(_readComplaint).toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
        names: {
          for (final row in rows)
            row.data()['resident_id'] as String:
                row.data()['resident_name'] as String? ?? '',
        },
      );
    },
  );

  Future<ComplaintDetails> getComplaintDetails(
    String id,
  ) => _authorized({LaundryRole.resident, LaundryRole.admin}, (
    actor,
    role,
  ) async {
    final row = await _complaints.doc(id).get();
    if (!row.exists) throw const LaundryException('Réclamation introuvable.');
    final complaint = _readComplaint(row);
    if (role != LaundryRole.admin && complaint.residentId != actor.id) {
      throw const LaundryException('Cette réclamation ne vous appartient pas.');
    }
    final (events, photos) = await (
      _scoped(
        _events
            .where('event_type', isEqualTo: 'complaint_status')
            .where('complaint_id', isEqualTo: id),
        actor,
        role,
      ).get(),
      _scoped(_photos.where('complaint_id', isEqualTo: id), actor, role).get(),
    ).wait;
    final eventRows = events.docs
      ..sort(
        (a, b) => (a.data()['revision'] as int).compareTo(
          b.data()['revision'] as int,
        ),
      );
    final photoRows = photos.docs..sort((a, b) => a.id.compareTo(b.id));
    return ComplaintDetails(
      complaint: complaint,
      role: role,
      events: [
        for (final event in eventRows)
          ComplaintEvent(
            id: event.id,
            oldStatus: event.data()['old_status'] == null
                ? null
                : ComplaintStatus.values.byName(
                    event.data()['old_status'] as String,
                  ),
            newStatus: ComplaintStatus.values.byName(
              event.data()['new_status'] as String,
            ),
            actorId: event.data()['actor_id'] as String,
            note: event.data()['note'] as String? ?? '',
            createdAt: _date(event.data()['created_at']),
          ),
      ],
      photos: [
        for (final photo in photoRows)
          ComplaintPhoto(
            bytes: (photo.data()['data'] as Blob).bytes,
            mimeType: photo.data()['content_type'] as String,
          ),
      ],
      names: {
        complaint.residentId: row.data()!['resident_name'] as String? ?? '',
        for (final event in eventRows)
          event.data()['actor_id'] as String:
              event.data()['actor_name'] as String? ?? '',
      },
    );
  });

  Future<String> createComplaint({
    required String laundryId,
    required ComplaintReason reason,
    required String description,
    String? lineId,
    List<ComplaintPhoto> photos = const [],
  }) => _authorized({LaundryRole.resident}, (actor, role) async {
    if (!const ComplaintService().validText(description)) {
      throw const LaundryException(
        'Décrivez le problème en 10 à 2000 caractères.',
      );
    }
    final open = await getComplaintInbox(laundryId: laundryId);
    if (open.complaints.any(
      (c) =>
          c.reason == reason &&
          (c.status == ComplaintStatus.submitted ||
              c.status == ComplaintStatus.reviewing),
    )) {
      throw const LaundryException(
        'Une réclamation pour ce motif est déjà en cours.',
      );
    }
    try {
      await validateComplaintPhotos(photos);
    } catch (_) {
      throw const LaundryException(
        'Photos invalides : 3 maximum, 900 Ko par photo.',
      );
    }
    final now = _clock().toUtc();
    final id =
        'CL${now.microsecondsSinceEpoch}-${math.Random.secure().nextInt(0x7fffffff).toRadixString(16)}';
    await _db.runTransaction((tx) async {
      final row = await tx.get(_items.doc(laundryId));
      if (!row.exists) {
        throw const LaundryException('Cette demande n’existe plus.');
      }
      final request = _readDetails(row);
      if (request.item.residentId != actor.id) {
        throw const LaundryException('Cette demande ne vous appartient pas.');
      }
      final line = request.lines.where((l) => l.id == lineId).firstOrNull;
      if (lineId != null && line == null) {
        throw const LaundryException('Sélectionnez un lot de cette demande.');
      }
      if (reason == ComplaintReason.treatmentDelay &&
          !const ComplaintService().confirmedTreatmentDelay(
            item: request.item,
            dueAt: request.dueAt,
            history: request.history,
            now: now,
          )) {
        throw const LaundryException(
          'Aucun retard de traitement vérifiable pour cette demande.',
        );
      }
      tx
        ..update(row.reference, {'has_complaint': true})
        ..set(_complaints.doc(id), {
          'laundry_id': laundryId,
          'resident_id': actor.id,
          'resident_name': actor.name,
          'line_id': lineId,
          'garment_snapshot': line?.garment,
          'reason': reason.name,
          'description': description.trim(),
          'status': 'submitted',
          'decision_reason': null,
          'photo_count': photos.length,
          'revision': 1,
          'resident_seen_revision': 1,
          'created_at': FieldValue.serverTimestamp(),
          'updated_at': FieldValue.serverTimestamp(),
        });
      for (final (index, photo) in photos.indexed) {
        tx.set(_photos.doc('${id}_$index'), {
          'complaint_id': id,
          'resident_id': actor.id,
          'content_type': photo.mimeType,
          'size': photo.bytes.length,
          'data': Blob(photo.bytes),
          'created_at': FieldValue.serverTimestamp(),
        });
      }
      _addEvent(
        tx,
        type: 'complaint_status',
        sourceId: id,
        laundryId: laundryId,
        residentId: actor.id,
        oldStatus: null,
        newStatus: 'submitted',
        actor: actor,
        revision: 1,
      );
    });
    _notify('${id}_1');
    return id;
  });

  Future<void> advanceComplaint(
    String id, {
    required int expectedRevision,
    required ComplaintStatus newStatus,
    String decisionReason = '',
  }) => _authorized({LaundryRole.admin}, (actor, role) async {
    final terminal =
        newStatus == ComplaintStatus.resolved ||
        newStatus == ComplaintStatus.rejected;
    if (terminal && !const ComplaintService().validText(decisionReason)) {
      throw const LaundryException(
        'Motivez la décision en 10 à 2000 caractères.',
      );
    }
    final note = terminal ? decisionReason.trim() : '';
    await _db.runTransaction((tx) async {
      final row = await tx.get(_complaints.doc(id));
      if (!row.exists) throw const LaundryException('Réclamation introuvable.');
      final current = _readComplaint(row);
      if (current.revision != expectedRevision) {
        throw const LaundryException('La réclamation a changé. Actualisez.');
      }
      if (!const ComplaintService().allows(current.status, newStatus)) {
        throw const LaundryException(
          'Transition de réclamation non autorisée.',
        );
      }
      tx.update(row.reference, {
        'status': newStatus.name,
        'decision_reason': terminal ? note : null,
        'revision': expectedRevision + 1,
        'updated_at': FieldValue.serverTimestamp(),
      });
      _addEvent(
        tx,
        type: 'complaint_status',
        sourceId: id,
        laundryId: current.laundryId,
        residentId: current.residentId,
        oldStatus: current.status.name,
        newStatus: newStatus.name,
        actor: actor,
        revision: expectedRevision + 1,
        note: note,
      );
    });
    _notify('${id}_${expectedRevision + 1}');
  });

  Future<void> markComplaintSeen(String id, {required int expectedRevision}) =>
      _authorized({LaundryRole.resident}, (actor, role) async {
        final row = await _complaints.doc(id).get();
        if (!row.exists) return;
        final current = _readComplaint(row);
        if (current.revision != expectedRevision ||
            current.residentSeenRevision >= expectedRevision) {
          return;
        }
        await row.reference.update({
          'resident_seen_revision': expectedRevision,
        });
      });
}
