/// The opinion a resident leaves once, after delivery.
class LaundryRating {
  const LaundryRating({
    required this.laundryId,
    required this.residentName,
    required this.stars,
    required this.comment,
    required this.createdAt,
  });
  final String laundryId, residentName, comment;
  final int stars;
  final DateTime createdAt;
}

double? averageStars(Iterable<LaundryRating> ratings) => ratings.isEmpty
    ? null
    : ratings.fold<int>(0, (sum, r) => sum + r.stars) / ratings.length;
