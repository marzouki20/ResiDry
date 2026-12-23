part of 'laundry_repository.dart';

extension LaundryLoyaltyOperations on LaundryRepository {
  /// Returns the secret code of the resident's own pass, created on first use.
  Future<LaundryPassCode> getPassCode(String id) => _authorized(
    {LaundryRole.resident},
    (actor, role) async {
      const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      final random = math.Random.secure();
      final fresh = [
        for (var i = 0; i < 20; i++) alphabet[random.nextInt(alphabet.length)],
      ].join();
      return _db.runTransaction((tx) async {
        final item = await tx.get(_items.doc(id));
        if (item.data()?['resident_id'] != actor.id) {
          throw const LaundryException('Cette demande ne vous appartient pas.');
        }
        final saved = await tx.get(_passes.doc(id));
        if (saved.exists) {
          return LaundryPassCode(id, saved.data()!['code'] as String);
        }
        tx.set(_passes.doc(id), {
          'code': fresh,
          'created_at': FieldValue.serverTimestamp(),
        });
        return LaundryPassCode(id, fresh);
      });
    },
  );

  // ----------------------------------------------------------------- ratings

  /// Ratings are an extra: a problem here must not hide the requests.
  Future<Map<String, LaundryRating>> _visibleRatings(
    LaundryAccount actor,
    LaundryRole role,
  ) async {
    if (role == LaundryRole.driver) return const {};
    try {
      final rows =
          await (role == LaundryRole.resident
                  ? _ratings.where('resident_id', isEqualTo: actor.id)
                  : _ratings)
              .get();
      return {
        for (final row in rows.docs)
          row.id: LaundryRating(
            laundryId: row.id,
            residentName: row.data()['resident_name'] as String? ?? '',
            stars: row.data()['stars'] as int,
            comment: row.data()['comment'] as String? ?? '',
            createdAt: _date(row.data()['created_at']),
          ),
      };
    } on FirebaseException {
      return const {};
    }
  }

  Future<void> rateRequest(
    String id, {
    required int stars,
    String comment = '',
  }) => _authorized({LaundryRole.resident}, (actor, role) async {
    final text = comment.trim();
    if (stars < 1 || stars > 5 || text.length > 500) {
      throw const LaundryException('Choisissez de 1 à 5 étoiles.');
    }
    await _db.runTransaction((tx) async {
      final item = (await tx.get(_items.doc(id))).data();
      if (item == null ||
          item['resident_id'] != actor.id ||
          item['status'] != LaundryStatus.delivered.name) {
        throw const LaundryException(
          'Seule une demande livrée peut être évaluée.',
        );
      }
      if ((await tx.get(_ratings.doc(id))).exists) {
        throw const LaundryException('Vous avez déjà évalué cette demande.');
      }
      tx.set(_ratings.doc(id), {
        'resident_id': actor.id,
        'resident_name': actor.name,
        'stars': stars,
        'comment': text,
        'created_at': FieldValue.serverTimestamp(),
      });
    });
  });

  // ----------------------------------------------------------------- loyalty

  Future<LaundryLoyalty> _loyaltyOf(String residentId) async =>
      const LoyaltyService().summarize(
        (await _items.where('resident_id', isEqualTo: residentId).get()).docs
            .map(_readDetails),
      );

  /// The resident asks; the administrator applies the free wash.
  Future<void> requestReward(String id) =>
      _authorized({LaundryRole.resident}, (actor, role) async {
        if ((await _loyaltyOf(actor.id)).available < 1) {
          throw const LaundryException('Aucun lavage offert disponible.');
        }
        await _changeReward(
          id,
          (data) =>
              data['resident_id'] == actor.id && data['reward_used'] != true,
          {'reward_requested': true},
        );
      });

  Future<void> applyReward(String id) => _authorized({LaundryRole.admin}, (
    actor,
    role,
  ) async {
    final item = (await _items.doc(id).get()).data();
    if (item == null) {
      throw const LaundryException('Cette demande n’existe plus.');
    }
    final balance = await _loyaltyOf(item['resident_id'] as String);
    // This request is itself one of the pending ones.
    if (balance.available + balance.pending < 1) {
      throw const LaundryException('Aucun lavage offert disponible.');
    }
    await _changeReward(
      id,
      (data) => data['reward_requested'] == true && data['reward_used'] != true,
      {'reward_requested': false, 'reward_used': true, 'price_confirmed': true},
      pricing: {
        'resident_id': item['resident_id'],
        'total_millimes': 0,
        'lines': <String, dynamic>{},
        'confirmed_by': actor.id,
        'confirmed_at': FieldValue.serverTimestamp(),
      },
    );
  });

  Future<void> _changeReward(
    String id,
    bool Function(_Row data) allowed,
    _Row changes, {
    _Row? pricing,
  }) => _db.runTransaction((tx) async {
    final row = await tx.get(_items.doc(id));
    final payment = await tx.get(_payments.doc(id));
    final data = row.data();
    if (data == null ||
        payment.exists ||
        data['status'] != LaundryStatus.deposited.name ||
        !allowed(data)) {
      throw const LaundryException('La demande a changé. Actualisez.');
    }
    tx.update(row.reference, {
      ...changes,
      'revision': (data['revision'] as int) + 1,
      'updated_at': FieldValue.serverTimestamp(),
    });
    if (pricing != null) tx.set(_pricing.doc(id), pricing);
  });
}
