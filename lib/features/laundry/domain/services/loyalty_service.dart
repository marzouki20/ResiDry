import '../../data/models/laundry_details.dart';
import '../models/laundry_item.dart';

class LaundryLoyalty {
  const LaundryLoyalty({
    required this.stamps,
    required this.available,
    required this.pending,
  });

  /// Washes already counted towards the next free one.
  final int stamps;

  /// Free washes that can still be requested.
  final int available;

  /// Free washes waiting for the administrator.
  final int pending;
}

/// Every delivered wash earns one stamp; a free wash does not. The balance is
/// always recalculated from the requests, so nobody can edit a points counter.
class LoyaltyService {
  const LoyaltyService();
  static const washesPerReward = 10;

  LaundryLoyalty summarize(Iterable<LaundryDetails> requests) {
    final earned = requests
        .where((d) => d.item.status == LaundryStatus.delivered && !d.rewardUsed)
        .length;
    final used = requests.where((d) => d.rewardUsed).length;
    final pending = requests
        .where(
          (d) =>
              d.rewardRequested &&
              !d.rewardUsed &&
              d.item.status == LaundryStatus.deposited,
        )
        .length;
    final left = earned ~/ washesPerReward - used - pending;
    return LaundryLoyalty(
      stamps: earned % washesPerReward,
      available: left < 0 ? 0 : left,
      pending: pending,
    );
  }
}
