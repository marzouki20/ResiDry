import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/resident_management_models.dart';
import '../../data/resident_management_store.dart';
import '../../mock/residents_mock_data.dart';
import '../../../../data/firebase_data_store.dart';

class ApartmentManagementPage extends StatefulWidget {
  const ApartmentManagementPage({super.key, this.onDataChanged});

  final Future<void> Function()? onDataChanged;
  @override
  State<ApartmentManagementPage> createState() =>
      _ApartmentManagementPageState();
}

class _ApartmentManagementPageState extends State<ApartmentManagementPage> {
  List<ManagedApartment> _apartments = const [];
  List<ManagedResidence> _residences = const [];
  List<ResidentProfile> _residents = const [];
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
      final result = await Future.wait([
        ResidentManagementStore.listApartments(),
        ResidentManagementStore.listResidences(),
        FirebaseDataStore.listResidents(),
      ]);
      if (mounted)
        setState(() {
          _apartments = result[0] as List<ManagedApartment>;
          _residences = result[1] as List<ManagedResidence>;
          _residents = result[2] as List<ResidentProfile>;
        });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Apartments',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
            IconButton.filled(
              onPressed: _residences.isEmpty ? null : () => _edit(),
              icon: const Icon(Icons.add),
              tooltip: 'Add apartment',
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_error != null)
          _ErrorMessage(
            message: ResidentManagementStore.describeError(
              'Loading apartments, residences, and residents',
              _error!,
            ),
            onRetry: _load,
          )
        else if (_apartments.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text('No apartments found.', textAlign: TextAlign.center),
          )
        else
          ..._apartments.map(_card),
      ],
    ),
  );

  Widget _card(ManagedApartment item) {
    final residence = _residences
        .where((value) => value.id == item.residenceId)
        .firstOrNull;
    final assigned = item.residentIds
        .map(
          (id) =>
              _residents
                  .where((resident) => resident.uid == id)
                  .firstOrNull
                  ?.fullName ??
              id,
        )
        .join(', ');
    return Card(
      child: ListTile(
        title: Text('Apartment ${item.number}'),
        subtitle: Text(
          '${residence?.name ?? 'Unknown residence'} · Floor ${item.floor}\nOccupancy ${item.occupancy}/${item.capacity}${assigned.isEmpty ? '' : '\n$assigned'}',
        ),
        isThreeLine: true,
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'edit') _edit(item);
            if (value == 'assign') _assign(item);
            if (value == 'delete') _delete(item);
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'edit', child: Text('Edit')),
            PopupMenuItem(value: 'assign', child: Text('Assign residents')),
            PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ),
    );
  }

  Future<void> _edit([ManagedApartment? apartment]) async {
    final result = await showDialog<ManagedApartment>(
      context: context,
      builder: (_) =>
          _ApartmentForm(apartment: apartment, residences: _residences),
    );
    if (result == null) return;
    try {
      await ResidentManagementStore.saveApartment(result);
      if (mounted) {
        _message('Apartment saved.');
        await _load();
        await widget.onDataChanged?.call();
      }
    } catch (error) {
      if (mounted) _message('Could not save apartment: $error');
    }
  }

  Future<void> _assign(ManagedApartment apartment) async {
    final selected = {...apartment.residentIds};
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Assign residents to ${apartment.number}'),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: _residents
                  .map(
                    (resident) => CheckboxListTile(
                      value: selected.contains(resident.uid),
                      title: Text(resident.fullName),
                      onChanged: (value) {
                        setDialogState(() {
                          if (value == true)
                            selected.add(resident.uid!);
                          else
                            selected.remove(resident.uid);
                        });
                      },
                    ),
                  )
                  .toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result != true) return;
    try {
      for (final id in selected.difference(apartment.residentIds.toSet()))
        await ResidentManagementStore.assignResident(
          apartmentId: apartment.id,
          residentUid: id,
        );
      for (final id in apartment.residentIds.toSet().difference(selected))
        await ResidentManagementStore.unassignResident(
          apartmentId: apartment.id,
          residentUid: id,
        );
      if (mounted) {
        _message('Assignments saved.');
        await _load();
        await widget.onDataChanged?.call();
      }
    } catch (error) {
      if (mounted) _message('Could not save assignments: $error');
    }
  }

  Future<void> _delete(ManagedApartment apartment) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete apartment?'),
        content: Text('Delete apartment ${apartment.number}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await ResidentManagementStore.deleteApartment(apartment.id);
      if (mounted) {
        _message('Apartment deleted.');
        await _load();
        await widget.onDataChanged?.call();
      }
    } catch (error) {
      if (mounted) _message('Could not delete apartment: $error');
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

class _ApartmentForm extends StatefulWidget {
  const _ApartmentForm({this.apartment, required this.residences});
  final ManagedApartment? apartment;
  final List<ManagedResidence> residences;
  @override
  State<_ApartmentForm> createState() => _ApartmentFormState();
}

class _ApartmentFormState extends State<_ApartmentForm> {
  final _formKey = GlobalKey<FormState>();
  late final _number = TextEditingController(text: widget.apartment?.number);
  late final _floor = TextEditingController(text: widget.apartment?.floor);
  late final _capacity = TextEditingController(
    text: widget.apartment?.capacity.toString(),
  );
  String? _residenceId;
  @override
  void initState() {
    super.initState();
    _residenceId =
        widget.apartment?.residenceId ??
        (widget.residences.isEmpty ? null : widget.residences.first.id);
  }

  @override
  void dispose() {
    _number.dispose();
    _floor.dispose();
    _capacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.apartment == null ? 'Add apartment' : 'Edit apartment'),
    content: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _residenceId,
              decoration: const InputDecoration(labelText: 'Residence'),
              items: widget.residences
                  .map(
                    (item) => DropdownMenuItem(
                      value: item.id,
                      child: Text(item.name),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _residenceId = value),
              validator: (value) => value == null ? 'Required' : null,
            ),
            _field(_number, 'Apartment number'),
            _field(_floor, 'Floor'),
            _field(_capacity, 'Capacity', keyboard: TextInputType.number),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboard,
  }) => TextFormField(
    controller: controller,
    keyboardType: keyboard,
    decoration: InputDecoration(labelText: label),
    validator: (value) =>
        value == null || value.trim().isEmpty ? 'Required' : null,
  );
  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final capacity = int.tryParse(_capacity.text.trim());
    if (capacity == null || capacity < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Capacity must be at least 1.')),
      );
      return;
    }
    if (widget.apartment != null && capacity < widget.apartment!.occupancy) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Capacity cannot be lower than current occupancy.'),
        ),
      );
      return;
    }
    Navigator.pop(
      context,
      ManagedApartment(
        id: widget.apartment?.id ?? '',
        residenceId: _residenceId!,
        number: _number.text.trim(),
        floor: _floor.text.trim(),
        capacity: capacity,
        residentIds: widget.apartment?.residentIds ?? const [],
      ),
    );
  }
}

class _ErrorMessage extends StatelessWidget {
  const _ErrorMessage({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}
