import 'package:flutter/material.dart';

import '../../data/association_request.dart';
import '../../data/resident_management_store.dart';

class AssociationRequestManagementPage extends StatefulWidget {
  const AssociationRequestManagementPage({super.key});
  @override
  State<AssociationRequestManagementPage> createState() =>
      _AssociationRequestManagementPageState();
}

class _AssociationRequestManagementPageState
    extends State<AssociationRequestManagementPage> {
  List<AssociationRequest> _requests = const [];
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
      final requests = await ResidentManagementStore.listAssociationRequests();
      if (mounted) setState(() => _requests = requests);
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
                  'Loading association requests',
                  _error!,
                ),
                textAlign: TextAlign.center,
              ),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ],
          )
        else if (_requests.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'No pending association requests.',
              textAlign: TextAlign.center,
            ),
          )
        else
          ..._requests.map(_card),
      ],
    ),
  );

  Widget _card(AssociationRequest request) => Card(
    child: ListTile(
      title: Text(
        request.residentName.isEmpty
            ? request.residentUid
            : request.residentName,
      ),
      subtitle: Text(
        'Residence: ${request.residenceId}\nApartment: ${request.apartmentId}',
      ),
      isThreeLine: true,
      trailing: Wrap(
        spacing: 4,
        children: [
          IconButton(
            tooltip: 'Approve',
            onPressed: () => _review(request, 'approved'),
            icon: const Icon(Icons.check, color: Colors.green),
          ),
          IconButton(
            tooltip: 'Reject',
            onPressed: () => _review(request, 'rejected'),
            icon: const Icon(Icons.close, color: Colors.red),
          ),
        ],
      ),
    ),
  );

  Future<void> _review(AssociationRequest request, String status) async {
    try {
      await ResidentManagementStore.reviewAssociationRequest(
        requestId: request.id,
        status: status,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              status == 'approved' ? 'Request approved.' : 'Request rejected.',
            ),
          ),
        );
        _load();
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ResidentManagementStore.describeError('Reviewing request', error),
            ),
          ),
        );
    }
  }
}
