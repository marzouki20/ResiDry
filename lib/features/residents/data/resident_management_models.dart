class ManagedResidence {
  const ManagedResidence({
    required this.id,
    required this.name,
    required this.address,
    required this.city,
    required this.capacity,
    required this.latitude,
    required this.longitude,
    this.radius = 300,
    this.status,
  });

  final String id;
  final String name;
  final String address;
  final String city;
  final int capacity;
  final double latitude;
  final double longitude;
  final double radius;
  final String? status;

  ManagedResidence copyWith({
    String? id,
    String? name,
    String? address,
    String? city,
    int? capacity,
    double? latitude,
    double? longitude,
    double? radius,
    String? status,
  }) => ManagedResidence(
    id: id ?? this.id,
    name: name ?? this.name,
    address: address ?? this.address,
    city: city ?? this.city,
    capacity: capacity ?? this.capacity,
    latitude: latitude ?? this.latitude,
    longitude: longitude ?? this.longitude,
    radius: radius ?? this.radius,
    status: status ?? this.status,
  );

  Map<String, Object?> toMap() => {
    'name': name,
    'address': address,
    'city': city,
    'capacity': capacity,
    'latitude': latitude,
    'longitude': longitude,
    'radius': radius,
    if (status != null) 'status': status,
  };

  factory ManagedResidence.fromMap(String id, Map<String, dynamic> map) =>
      ManagedResidence(
        id: id,
        name: map['name'] as String? ?? '',
        address: map['address'] as String? ?? '',
        city: map['city'] as String? ?? '',
        capacity: (map['capacity'] as num?)?.toInt() ?? 0,
        latitude: (map['latitude'] as num?)?.toDouble() ?? 0,
        longitude: (map['longitude'] as num?)?.toDouble() ?? 0,
        radius: (map['radius'] as num?)?.toDouble() ?? 300,
        status: map['status'] as String?,
      );
}

class ManagedApartment {
  const ManagedApartment({
    required this.id,
    required this.residenceId,
    required this.number,
    required this.floor,
    required this.capacity,
    required this.residentIds,
  });

  final String id;
  final String residenceId;
  final String number;
  final String floor;
  final int capacity;
  final List<String> residentIds;

  int get occupancy => residentIds.length;

  Map<String, Object?> toMap() => {
    'residenceId': residenceId,
    'number': number,
    'floor': floor,
    'capacity': capacity,
    'residentIds': residentIds,
  };

  factory ManagedApartment.fromMap(String id, Map<String, dynamic> map) =>
      ManagedApartment(
        id: id,
        residenceId: map['residenceId'] as String? ?? '',
        number: map['number'] as String? ?? '',
        floor: map['floor'] as String? ?? '',
        capacity: (map['capacity'] as num?)?.toInt() ?? 1,
        residentIds: (map['residentIds'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
      );
}

class ApartmentMetadata {
  const ApartmentMetadata({
    required this.id,
    required this.residenceId,
    required this.number,
    required this.floor,
    required this.capacity,
    required this.isAvailable,
  });

  final String id;
  final String residenceId;
  final String number;
  final String floor;
  final int capacity;
  final bool isAvailable;

  Map<String, Object?> toMap() => {
    'residenceId': residenceId,
    'number': number,
    'floor': floor,
    'capacity': capacity,
    'isAvailable': isAvailable,
  };

  factory ApartmentMetadata.fromApartment(ManagedApartment apartment) =>
      ApartmentMetadata(
        id: apartment.id,
        residenceId: apartment.residenceId,
        number: apartment.number,
        floor: apartment.floor,
        capacity: apartment.capacity,
        isAvailable: apartment.occupancy < apartment.capacity,
      );

  factory ApartmentMetadata.fromMap(String id, Map<String, dynamic> map) =>
      ApartmentMetadata(
        id: id,
        residenceId: map['residenceId'] as String? ?? '',
        number: map['number'] as String? ?? '',
        floor: map['floor'] as String? ?? '',
        capacity: (map['capacity'] as num?)?.toInt() ?? 0,
        isAvailable: map['isAvailable'] as bool? ?? false,
      );
}
