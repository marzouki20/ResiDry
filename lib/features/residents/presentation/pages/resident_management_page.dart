import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/resident_management_store.dart';
import 'apartment_management_page.dart';
import 'association_request_management_page.dart';
import 'residence_management_page.dart';
import 'resident_list_panel.dart';

class ResidentManagementPage extends StatefulWidget {
  const ResidentManagementPage({super.key});
  @override
  State<ResidentManagementPage> createState() => _ResidentManagementPageState();
}

class _ResidentManagementPageState extends State<ResidentManagementPage> {
  Map<String, int> _counts = const {};
  Object? _error;

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  Future<void> _loadCounts() async {
    try {
      final counts = await ResidentManagementStore.counts();
      if (mounted) setState(() => _counts = counts);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    child: Column(
      children: [
        if (_error != null)
          MaterialBanner(
            content: Text(
              ResidentManagementStore.describeError(
                'Loading dashboard counts',
                _error!,
              ),
            ),
            actions: [
              TextButton(onPressed: _loadCounts, child: const Text('Retry')),
            ],
          ),
        SizedBox(
          height: 92,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            children: [
              _countCard('Residents', _counts['residents']),
              _countCard('Residences', _counts['residences']),
              _countCard('Apartments', _counts['apartments']),
            ],
          ),
        ),
        const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: AppColors.navy,
          tabs: [
            Tab(text: 'Résidents'),
            Tab(text: 'Résidences'),
            Tab(text: 'Appartements'),
            Tab(text: "Demandes d'association"),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              ResidentListPanel(),
              ResidenceManagementPage(onDataChanged: _loadCounts),
              ApartmentManagementPage(onDataChanged: _loadCounts),
              AssociationRequestManagementPage(),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _countCard(String label, int? value) => Container(
    width: 125,
    height: 64,
    margin: const EdgeInsets.only(right: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.line),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          value?.toString() ?? '—',
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: AppColors.navy,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ),
      ],
    ),
  );
}
