import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/resident_management_models.dart';
import '../../data/resident_management_store.dart';

class ResidencePage extends StatefulWidget {
  const ResidencePage({super.key});

  @override
  State<ResidencePage> createState() => _ResidencePageState();
}

class _ResidencePageState extends State<ResidencePage> {
  ManagedResidence? _residence;
  ManagedApartment? _apartment;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final apartments = await ResidentManagementStore.listMyApartments();
      final apartment = apartments.isEmpty ? null : apartments.first;
      ManagedResidence? residence;
      if (apartment != null) {
        final residences = await ResidentManagementStore.listActiveResidences();
        for (final value in residences) {
          if (value.id == apartment.residenceId) {
            residence = value;
            break;
          }
        }
      }
      if (mounted) {
        setState(() {
          _apartment = apartment;
          _residence = residence;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          _stateMessage(
            ResidentManagementStore.describeError(
              'Loading your residence',
              _error!,
            ),
            TextButton(onPressed: _load, child: const Text('Try again')),
          )
        else if (_residence == null || _apartment == null)
          _stateMessage(
            'No residence or apartment is associated with your account yet.',
            null,
          )
        else ...[
          _InfoCard(
            title: 'My residence',
            icon: Icons.home_outlined,
            children: [
              _row('Name', _residence!.name),
              _row('Address', _residence!.address),
              _row('City', _residence!.city),
            ],
          ),
          const SizedBox(height: 16),
          _InfoCard(
            title: 'My apartment',
            icon: Icons.apartment_outlined,
            children: [
              _row('Apartment number', _apartment!.number),
              _row('Floor', _apartment!.floor),
              _row('Capacity', '${_apartment!.capacity}'),
              _row(
                'Occupancy',
                '${_apartment!.occupancy}/${_apartment!.capacity}',
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 260,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: LatLng(
                    _residence!.latitude,
                    _residence!.longitude,
                  ),
                  initialZoom: 14,
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.residry.app',
                  ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: LatLng(
                          _residence!.latitude,
                          _residence!.longitude,
                        ),
                        width: 48,
                        height: 48,
                        child: const Icon(
                          Icons.location_on,
                          color: AppColors.coral,
                          size: 40,
                        ),
                      ),
                    ],
                  ),
                  const RichAttributionWidget(
                    attributions: [
                      TextSourceAttribution('OpenStreetMap contributors'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _stateMessage(String message, Widget? action) => Padding(
    padding: const EdgeInsets.all(32),
    child: Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        ?action,
      ],
    ),
  );

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: AppColors.muted)),
        ),
        Expanded(
          child: Text(
            value.isEmpty ? 'Not available' : value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: AppColors.navy,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.title,
    required this.icon,
    required this.children,
  });
  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: AppColors.navy),
            const SizedBox(width: 10),
            Text(
              title,
              style: const TextStyle(
                color: AppColors.navy,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        ...children,
      ],
    ),
  );
}
