enum LaundryStatus { deposited, processing, ready, delivered }

extension LaundryStatusLabel on LaundryStatus {
  String get label => switch (this) {
    LaundryStatus.deposited => 'Déposé',
    LaundryStatus.processing => 'En traitement',
    LaundryStatus.ready => 'Prêt',
    LaundryStatus.delivered => 'Livré',
  };
}

class LaundryItem {
  /// Identifies this request, not a user account.
  final String id;

  /// Firebase uid of the resident who owns the request.
  final String? residentId;
  final String residentName;

  /// Historical text stored on the request; residentName may be resolved live.
  final String residentNameSnapshot;
  final String serviceType;
  final LaundryStatus status;
  final double price;
  final bool priceConfirmed;
  final DateTime createdAt;

  LaundryItem({
    required this.id,
    this.residentId,
    required this.residentName,
    String? residentNameSnapshot,
    required this.serviceType,
    required this.status,
    required this.price,
    this.priceConfirmed = false,
    DateTime? createdAt,
  }) : residentNameSnapshot = residentNameSnapshot ?? residentName,
       createdAt = createdAt ?? DateTime.now().toUtc();

  LaundryItem copyWith({
    String? id,
    String? residentId,
    String? residentName,
    String? serviceType,
    LaundryStatus? status,
    double? price,
    bool? priceConfirmed,
  }) => LaundryItem(
    id: id ?? this.id,
    residentId: residentId ?? this.residentId,
    residentName: residentName ?? this.residentName,
    residentNameSnapshot: residentNameSnapshot,
    serviceType: serviceType ?? this.serviceType,
    status: status ?? this.status,
    price: price ?? this.price,
    priceConfirmed: priceConfirmed ?? this.priceConfirmed,
    createdAt: createdAt,
  );
}
