import 'package:flutter/material.dart';

import '../../data/association_request.dart';
import '../../data/resident_management_models.dart';
import '../../data/resident_management_store.dart';

class ResidentAssociationPage extends StatefulWidget {
  const ResidentAssociationPage({super.key});

  @override
  State<ResidentAssociationPage> createState() =>
      _ResidentAssociationPageState();
}

class _ResidentAssociationPageState extends State<ResidentAssociationPage> {
  List<ManagedResidence> _residences = const [];
  List<ManagedApartment> _apartments = const [];
  List<AssociationRequest> _requests = const [];
  ManagedResidence? _selectedResidence;
  ManagedApartment? _selectedApartment;
  Object? _error;
  bool _loading = true;
  bool _submitting = false;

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
      final residences = await ResidentManagementStore.listActiveResidences();
      final requests =
          await ResidentManagementStore.listMyAssociationRequests();
      if (mounted) {
        setState(() {
          _residences = residences;
          _requests = requests;
          _selectedResidence = null;
          _apartments = const [];
          _selectedApartment = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _selectResidence(ManagedResidence? value) async {
    setState(() {
      _selectedResidence = value;
      _selectedApartment = null;
      _apartments = const [];
      _error = null;
    });
    if (value == null) return;
    try {
      final apartments = await ResidentManagementStore.listAvailableApartments(
        value.id,
      );
      if (mounted) setState(() => _apartments = apartments);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _submit() async {
    final residence = _selectedResidence;
    final apartment = _selectedApartment;
    if (residence == null || apartment == null || _submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ResidentManagementStore.createAssociationRequest(
        residenceId: residence.id,
        apartmentId: apartment.id,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Association request submitted.')),
        );
        await _load();
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Association requests',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose an available residence and apartment. Only an administrator can approve it.',
        ),
        const SizedBox(height: 18),
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_error != null)
          Column(
            children: [
              Text(
                ResidentManagementStore.describeError(
                  'Association requests',
                  _error!,
                ),
                textAlign: TextAlign.center,
              ),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ],
          )
        else ...[
          DropdownButtonFormField<ManagedResidence>(
            key: ValueKey(_selectedResidence?.id),
            initialValue: _selectedResidence,
            decoration: const InputDecoration(labelText: 'Residence'),
            items: _residences
                .map(
                  (residence) => DropdownMenuItem(
                    value: residence,
                    child: Text(residence.name),
                  ),
                )
                .toList(),
            onChanged: _selectResidence,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<ManagedApartment>(
            key: ValueKey(_selectedApartment?.id),
            initialValue: _selectedApartment,
            decoration: const InputDecoration(labelText: 'Apartment'),
            items: _apartments
                .map(
                  (apartment) => DropdownMenuItem(
                    value: apartment,
                    child: Text(
                      '${apartment.number} · Floor ${apartment.floor}',
                    ),
                  ),
                )
                .toList(),
            onChanged: (value) => setState(() => _selectedApartment = value),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Submit request'),
          ),
          const SizedBox(height: 24),
          const Text(
            'My request history',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (_requests.isEmpty)
            const Text('No association requests yet.')
          else
            ..._requests.map(_requestCard),
        ],
      ],
    ),
  );

  Widget _requestCard(AssociationRequest request) => Card(
    child: ListTile(
      title: Text('${request.residenceId} · ${request.apartmentId}'),
      subtitle: Text(
        request.reason?.isNotEmpty == true
            ? request.reason!
            : 'Status: ${request.status}',
      ),
      trailing: Chip(label: Text(request.status)),
    ),
  );
}
