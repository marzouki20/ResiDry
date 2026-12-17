import 'package:flutter/material.dart';

import 'driver_documents.dart';
import 'service_zone.dart';

/// Vehicles a driver can register. `id` is the value stored in Firestore
/// (`drivers.vehicle_type`), `label` is what the driver sees.
enum VehicleType {
  bike('bike', 'Vélo', Icons.pedal_bike_rounded, 5, 30, 15),
  motorbike(
    'motorbike',
    'Moto / Scooter',
    Icons.two_wheeler_rounded,
    10,
    60,
    30,
  ),
  // Car and van: the driver types any load from the minimum; the real
  // maximum is the carte grise payload (PTAC − poids à vide − conducteur).
  // The max here is only a sanity ceiling for the input.
  car('car', 'Voiture', Icons.directions_car_rounded, 20, 2000, 150),
  van('van', 'Camionnette', Icons.local_shipping_rounded, 100, 5000, 400);

  const VehicleType(
    this.id,
    this.label,
    this.icon,
    this.minCapacityKg,
    this.maxCapacityKg,
    this.defaultCapacityKg,
  );

  final String id;
  final String label;
  final IconData icon;
  final double minCapacityKg;
  final double maxCapacityKg;
  final double defaultCapacityKg;

  /// The maximum load comes from the carte grise, not from a fixed limit.
  bool get capacityFromPapers => this == car || this == van;

  /// Error for a typed capacity, or null when it can be used.
  String? capacityError(double? kg) {
    if (kg == null) return 'Indiquez la charge en kg.';
    if (kg < minCapacityKg) {
      return 'Minimum ${minCapacityKg.toStringAsFixed(0)} kg pour ce véhicule.';
    }
    if (kg > maxCapacityKg) {
      return 'Valeur trop élevée (${maxCapacityKg.toStringAsFixed(0)} kg max).';
    }
    return null;
  }

  static VehicleType? fromId(String? id) {
    for (final type in values) {
      if (type.id == id) return type;
    }
    return null;
  }
}

/// Everything the driver enters during onboarding. Kept as one object so
/// each step reads and writes the same data and nothing is lost when the
/// driver goes back, or closes the app and comes back later.
class DriverOnboardingDraft {
  const DriverOnboardingDraft({
    this.step = 0,
    this.vehicle,
    this.capacityKg,
    this.zone,
    this.details = const VehicleDetails(),
    this.photos = const {},
  });

  /// Last step index; the steps are vehicle, documents, zone, activation.
  static const lastStep = 3;

  final int step;
  final VehicleType? vehicle;
  final double? capacityKg;
  final ServiceZone? zone;

  /// Values read from the driver's papers.
  final VehicleDetails details;

  /// Document photos, keyed by [documentKey].
  final Map<String, DocumentPhoto> photos;

  bool get hasVehicle => vehicle != null && capacityKg != null;
  bool get hasZone => zone != null;

  /// Every photo the chosen vehicle requires, as (kind, side) pairs.
  List<(DocumentKind, DocumentSide)> get requiredPhotos => [
    for (final kind in DocumentKind.requiredFor(vehicle))
      for (final side in kind.sides) (kind, side),
  ];

  DocumentPhoto? photo(DocumentKind kind, DocumentSide side) =>
      photos[documentKey(kind, side)];

  DriverOnboardingDraft copyWith({
    int? step,
    VehicleType? vehicle,
    double? capacityKg,
    ServiceZone? zone,
    VehicleDetails? details,
    Map<String, DocumentPhoto>? photos,
  }) {
    return DriverOnboardingDraft(
      step: step ?? this.step,
      vehicle: vehicle ?? this.vehicle,
      capacityKg: capacityKg ?? this.capacityKg,
      zone: zone ?? this.zone,
      details: details ?? this.details,
      photos: photos ?? this.photos,
    );
  }

  Map<String, dynamic> toJson() => {
    'step': step,
    'vehicle_type': vehicle?.id,
    'capacity_kg': capacityKg,
    'service_zone': zone?.toMap(),
    'vehicle_details': details.toJson(),
    'documents': {
      for (final entry in photos.entries) entry.key: entry.value.toJson(),
    },
  };

  factory DriverOnboardingDraft.fromJson(Map<String, dynamic> json) {
    final step = json['step'];
    final capacity = json['capacity_kg'];
    final rawPhotos = json['documents'];
    final photos = <String, DocumentPhoto>{};
    if (rawPhotos is Map) {
      for (final value in rawPhotos.values) {
        final photo = DocumentPhoto.fromJson(value);
        if (photo != null) photos[photo.key] = photo;
      }
    }
    return DriverOnboardingDraft(
      step: step is int ? step.clamp(0, lastStep) : 0,
      vehicle: VehicleType.fromId(json['vehicle_type'] as String?),
      capacityKg: capacity is num ? capacity.toDouble() : null,
      zone: ServiceZone.fromMap(json['service_zone']),
      details: VehicleDetails.fromJson(json['vehicle_details']),
      photos: photos,
    );
  }
}
