import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../data/firebase_data_store.dart';
import '../../mock/residents_mock_data.dart';
import '../../data/resident_management_store.dart';

class ResidentListPanel extends StatefulWidget {
  const ResidentListPanel({super.key});
  @override
  State<ResidentListPanel> createState() => _ResidentListPanelState();
}

class _ResidentListPanelState extends State<ResidentListPanel> {
  final _searchController = TextEditingController();
  List<ResidentProfile> _residents = const [];
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final residents = await FirebaseDataStore.listResidents();
      if (mounted) setState(() => _residents = residents);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final residents = _residents
        .where(
          (resident) =>
              query.isEmpty ||
              resident.fullName.toLowerCase().contains(query) ||
              resident.email.toLowerCase().contains(query),
        )
        .toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _searchController,
            decoration: const InputDecoration(
              labelText: 'Search by name or email',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null)
            _StateMessage(
              message: ResidentManagementStore.describeError(
                'Loading residents',
                _error!,
              ),
              action: TextButton(
                onPressed: _load,
                child: const Text('Try again'),
              ),
            )
          else if (residents.isEmpty)
            const _StateMessage(message: 'No residents found.')
          else
            ...residents.map(
              (resident) => Card(
                child: ListTile(
                  onTap: () => _details(resident),
                  leading: CircleAvatar(
                    backgroundColor: AppColors.navy,
                    child: Text(
                      resident.initials,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  title: Text(resident.fullName),
                  subtitle: Text(resident.email),
                  trailing: IconButton(
                    onPressed: () => _edit(resident),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _details(ResidentProfile resident) => showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(resident.fullName),
      content: Text(
        'Email: ${resident.email}\nPhone: ${resident.phone}\nResidence: ${resident.residenceName}\nApartment: ${resident.apartmentNumber}\nFloor: ${resident.floor}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Future<void> _edit(ResidentProfile resident) async {
    final updatedResident = await showDialog<ResidentProfile>(
      context: context,
      builder: (_) => _EditResidentDialog(resident: resident),
    );
    if (!mounted || updatedResident == null || resident.uid == null) return;
    try {
      await FirebaseDataStore.updateResidentAsAdmin(updatedResident);
      if (mounted) {
        _message('Resident updated.');
        await _load();
      }
    } catch (error) {
      if (mounted) _message('Could not update resident: $error');
    }
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
}

class _EditResidentDialog extends StatefulWidget {
  const _EditResidentDialog({required this.resident});

  final ResidentProfile resident;

  @override
  State<_EditResidentDialog> createState() => _EditResidentDialogState();
}

class _EditResidentDialogState extends State<_EditResidentDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _firstNameController = TextEditingController(
    text: widget.resident.firstName,
  );
  late final TextEditingController _lastNameController = TextEditingController(
    text: widget.resident.lastName,
  );
  late final TextEditingController _phoneController = TextEditingController(
    text: widget.resident.phone,
  );

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit resident'),
    content: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _field(_firstNameController, 'First name'),
            _field(_lastNameController, 'Last name'),
            _field(_phoneController, 'Phone'),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label),
      validator: (value) =>
          value == null || value.trim().isEmpty ? 'Required' : null,
    ),
  );

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(
      widget.resident.copyWith(
        firstName: _firstNameController.text.trim(),
        lastName: _lastNameController.text.trim(),
        phone: _phoneController.text.trim(),
      ),
    );
  }
}

class _StateMessage extends StatelessWidget {
  const _StateMessage({required this.message, this.action});
  final String message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        ..._optionalAction,
      ],
    ),
  );

  List<Widget> get _optionalAction => action == null ? const [] : [action!];
}
