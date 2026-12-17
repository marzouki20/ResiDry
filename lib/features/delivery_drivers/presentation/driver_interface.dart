import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../models/delivery_order.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../casiers/presentation/widgets/casier_components.dart';
import '../../../database/firebase_connection.dart';
import '../data/driver_zone_repository.dart';
import '../data/driver_tracking_service.dart';
import '../data/incident_repository.dart';
import '../data/mission_repository.dart';
import '../models/mission.dart';
import 'mission_debug_page.dart';
import 'incidents/my_incidents_page.dart';
import 'map/driver_map_page.dart';
import 'missions/mission_detail_page.dart';
import 'missions/mission_ui.dart';
import 'missions/missions_list_page.dart';
import 'navigation/driver_navigation_bar.dart';
import 'widgets/driver_components.dart';
import '../data/driver_contract_repository.dart';
import 'contract/driver_contract_page.dart';
import '../data/driver_live_data.dart';
import 'notifications/driver_notifications_view.dart';
import 'profile/driver_profile_view.dart';

class DriverInterface extends StatefulWidget {
  const DriverInterface({super.key, this.userName});

  final String? userName;

  @override
  State<DriverInterface> createState() => _DriverInterfaceState();
}

class _DriverInterfaceState extends State<DriverInterface> {
  int _selectedIndex = 0;

  /// Off until the driver turns « En service » on: that starts the GPS
  /// tracking (foreground service on Android).
  bool _isOnDuty = false;
  String _filter = 'Toutes';
  String _searchQuery = '';

  late final List<DeliveryOrder> _orders = List<DeliveryOrder>.of(
    demoDeliveryOrders,
  );

  /// Signed-in Firebase driver; null in demo mode (no Firebase), where the
  /// pages keep their demo orders.
  final String? _uid = Firebase.apps.isEmpty
      ? null
      : FirebaseConnection.auth.currentUser?.uid;
  late final MissionRepository _missionRepository = MissionRepository();

  /// Live profile, statistics and notifications of the signed-in driver.
  late final DriverLiveData? _live = _uid == null
      ? null
      : DriverLiveData.firestore(
          uid: _uid,
          firestore: FirebaseConnection.firestore,
          missions: _missionRepository.streamAllMissionsForDriver(_uid),
          incidents: IncidentRepository().streamMyIncidents(_uid),
        );

  void _select(int index) {
    setState(() => _selectedIndex = index);
    if (index == 3) _live?.markSeen();
  }

  /// Sends the position every 20 s while on duty.
  late final DriverTrackingService _tracking = DriverTrackingService();

  @override
  void dispose() {
    _tracking.dispose();
    _live?.dispose();
    super.dispose();
  }

  Future<void> _setOnDuty(bool value) async {
    if (_uid == null) {
      // Demo mode: no Firebase, nothing to send.
      setState(() => _isOnDuty = value);
      return;
    }
    if (!value) {
      await _tracking.stop();
      if (!mounted) return;
      setState(() => _isOnDuty = false);
      _showMessage('Vous êtes hors service : position non partagée.');
      return;
    }
    setState(() => _isOnDuty = true);
    final ok = await _tracking.start();
    if (!mounted) return;
    if (!ok) {
      setState(() => _isOnDuty = false);
      _showMessage(_tracking.error ?? 'Impossible d’activer la localisation.');
      return;
    }
    _showMessage(
      'En service : votre position est envoyée toutes les 20 s, même '
      'écran éteint.',
    );
  }

  /// Today's missions, shared by the dashboard widgets.
  late final Stream<List<Mission>>? _todayMissions = _uid == null
      ? null
      : _missionRepository
            .streamMissionsForDriver(_uid, DateTime.now())
            .asBroadcastStream();

  @override
  Widget build(BuildContext context) {
    const titles = [
      'Tableau de bord',
      'Mes livraisons',
      'Accès Casiers IoT',
      'Notifications',
      'Mon profil',
      'Carte',
      'Mes incidents',
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          titles[_selectedIndex],
          style: const TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
          ),
        ),
        backgroundColor: AppColors.cream,
        surfaceTintColor: Colors.transparent,
        leading: Builder(
          builder: (context) => IconButton(
            tooltip: 'Ouvrir le menu',
            onPressed: () => Scaffold.of(context).openDrawer(),
            icon: const Icon(Icons.menu_rounded),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => _select(3),
            icon: _live == null
                ? const Icon(Icons.notifications_none_rounded)
                : ListenableBuilder(
                    listenable: _live,
                    builder: (context, _) => Badge(
                      key: const ValueKey('notif-badge'),
                      isLabelVisible: _live.unread > 0,
                      label: Text('${_live.unread}'),
                      child: const Icon(Icons.notifications_none_rounded),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      drawer: DriverNavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          _select(index);
          Navigator.of(context).pop();
        },
        onLogout: _logout,
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          _dashboard(),
          _missionsPage(),
          _lockersPage(),
          _notificationsPage(),
          _profilePage(),
          _mapPage(),
          _incidentsPage(),
        ],
      ),
    );
  }

  Widget _dashboard() {
    final pendingCount = _orders.where((o) => o.status == 'À récupérer').length;
    final inTransitCount = _orders
        .where((o) => o.status.contains('transit'))
        .length;
    final completedCount = _orders
        .where((o) => o.status == 'Déposé au casier' || o.status == 'Livré')
        .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        // Long press on the title opens the hidden mission debug screen
        // (debug builds only).
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onLongPress: kDebugMode ? () => MissionDebugPage.open(context) : null,
          child: PageHeading(
            title:
                'Bonjour${widget.userName == null ? '' : ', ${widget.userName}'}',
            subtitle: 'Bienvenue dans votre espace livreur ResiDry.',
            trailing: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: AppColors.line),
              ),
              child: const Icon(
                Icons.local_shipping_outlined,
                color: AppColors.cyan,
                size: 23,
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: _isOnDuty
                ? const Color(0xFFE6F8F6)
                : const Color(0xFFFFF0F0),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _isOnDuty ? AppColors.cyan : const Color(0xFFFF8B8B),
            ),
          ),
          child: Row(
            children: [
              Icon(
                _isOnDuty
                    ? Icons.check_circle_outline_rounded
                    : Icons.pause_circle_outline_rounded,
                color: _isOnDuty ? AppColors.cyan : const Color(0xFFE45858),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isOnDuty
                          ? 'Statut : En Service'
                          : 'Statut : Hors Service',
                      style: TextStyle(
                        color: _isOnDuty
                            ? AppColors.navy
                            : const Color(0xFFE45858),
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      _isOnDuty
                          ? 'Position partagée toutes les 20 s, même écran éteint'
                          : 'Position non partagée · aucune mission proposée',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _isOnDuty,
                activeThumbColor: AppColors.cyan,
                onChanged: _tracking.state == TrackingState.starting
                    ? null
                    : _setOnDuty,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (_todayMissions == null)
          GridView.count(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1.15,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              DriverMetricCard(
                label: 'Missions du jour',
                value: '${_orders.length}',
                icon: Icons.assignment_outlined,
              ),
              DriverMetricCard(
                label: 'À récupérer',
                value: '$pendingCount',
                icon: Icons.pending_actions_rounded,
                color: const Color(0xFFE77B32),
              ),
              DriverMetricCard(
                label: 'En transit',
                value: '$inTransitCount',
                icon: Icons.directions_bike_rounded,
                color: AppColors.navy,
              ),
              DriverMetricCard(
                label: 'Complétées',
                value: '$completedCount',
                icon: Icons.task_alt_rounded,
                color: AppColors.cyan,
              ),
            ],
          )
        else
          StreamBuilder<List<Mission>>(
            stream: _todayMissions,
            builder: (context, snapshot) {
              final counts = MissionCounts(snapshot.data ?? const []);
              return GridView.count(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.15,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  DriverMetricCard(
                    label: 'Missions du jour',
                    value: '${counts.total}',
                    icon: Icons.assignment_outlined,
                  ),
                  DriverMetricCard(
                    label: 'À faire',
                    value: '${counts.toDo}',
                    icon: Icons.pending_actions_rounded,
                    color: const Color(0xFFE77B32),
                  ),
                  DriverMetricCard(
                    label: 'En cours',
                    value: '${counts.inProgress}',
                    icon: Icons.directions_bike_rounded,
                    color: AppColors.navy,
                  ),
                  DriverMetricCard(
                    label: 'Terminées',
                    value: '${counts.done}',
                    icon: Icons.task_alt_rounded,
                    color: AppColors.cyan,
                  ),
                ],
              );
            },
          ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.navy,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.qr_code_scanner_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Déverrouillage Casier IoT',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Scanner ou ouvrir à distance',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
              ElevatedButton(
                onPressed: () => setState(() => _selectedIndex = 2),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.cyan,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Accéder'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        SectionTitle(
          'Missions récentes',
          action: 'Voir tout',
          onAction: () => setState(() => _selectedIndex = 1),
        ),
        const SizedBox(height: 10),
        if (_todayMissions == null)
          for (final order in _orders.take(2))
            DeliveryOrderCard(
              order: order,
              onAdvanceStatus: () => _advanceOrderStatus(order),
              onOpenLocker: () => _showUnlockDialog(order.lockerId),
            )
        else
          StreamBuilder<List<Mission>>(
            stream: _todayMissions,
            builder: (context, snapshot) {
              // Next missions to handle: in progress first, then by time.
              final open =
                  (snapshot.data ?? const <Mission>[])
                      .where((m) => !m.status.isFinal)
                      .toList()
                    ..sort((a, b) {
                      if (a.status.isActive != b.status.isActive) {
                        return a.status.isActive ? -1 : 1;
                      }
                      return a.timeWindowStart.compareTo(b.timeWindowStart);
                    });
              if (snapshot.hasData && open.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                      'Aucune mission en attente aujourd’hui.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  ),
                );
              }
              return Column(
                children: [
                  for (final mission in open.take(3))
                    MissionTile(
                      mission: mission,
                      now: DateTime.now(),
                      onTap: () => MissionDetailPage.open(
                        context,
                        missionId: mission.id,
                        repository: _missionRepository,
                        onOpenLocker: _showUnlockDialog,
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _incidentsPage() {
    final uid = _uid;
    if (uid == null) {
      return const Center(
        child: Text(
          'Les incidents nécessitent une connexion Firebase.',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    }
    return MyIncidentsPage(uid: uid, repository: IncidentRepository());
  }

  Widget _mapPage() {
    final uid = _uid;
    if (uid == null) {
      return const Center(
        child: Text(
          'La carte nécessite une connexion Firebase.',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    }
    return DriverMapPage(
      uid: uid,
      missions: _missionRepository,
      tracking: _tracking,
      onOpenLocker: _showUnlockDialog,
    );
  }

  Widget _missionsPage() {
    final uid = _uid;
    if (uid != null) {
      return MissionsListPage(
        uid: uid,
        repository: _missionRepository,
        onOpenLocker: _showUnlockDialog,
      );
    }
    final filteredOrders = _orders.where((o) {
      final matchesSearch =
          o.id.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          o.residentName.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          o.lockerId.toLowerCase().contains(_searchQuery.toLowerCase());

      final matchesFilter = switch (_filter) {
        'À récupérer' => o.status == 'À récupérer',
        'En transit' => o.status.contains('transit') || o.status == 'En lavage',
        'Livrées' => o.status == 'Déposé au casier' || o.status == 'Livré',
        _ => true,
      };

      return matchesSearch && matchesFilter;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        const PageHeading(
          title: 'Mes livraisons',
          subtitle: 'Gérez vos collectes et dépôts de linge dans la résidence.',
        ),
        const SizedBox(height: 18),
        TextField(
          onChanged: (val) => setState(() => _searchQuery = val),
          decoration: InputDecoration(
            hintText: 'Rechercher commande, casier, résident...',
            prefixIcon: const Icon(Icons.search_rounded),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: const BorderSide(color: AppColors.line),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: const BorderSide(color: AppColors.line),
            ),
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final cat in [
                'Toutes',
                'À récupérer',
                'En transit',
                'Livrées',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(cat),
                    selected: _filter == cat,
                    onSelected: (_) => setState(() => _filter = cat),
                    selectedColor: AppColors.cyan.withValues(alpha: 0.18),
                    side: BorderSide(
                      color: _filter == cat ? AppColors.cyan : AppColors.line,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        for (final order in filteredOrders)
          DeliveryOrderCard(
            order: order,
            onAdvanceStatus: () => _advanceOrderStatus(order),
            onOpenLocker: () => _showUnlockDialog(order.lockerId),
          ),
        if (filteredOrders.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(
              child: Text(
                'Aucune livraison trouvée.',
                style: TextStyle(color: AppColors.muted),
              ),
            ),
          ),
      ],
    );
  }

  Widget _lockersPage() {
    final assignedLockers = [
      ('C-024', 'Mohamed Khalil', 'A-204', '5.2 kg', true),
      ('C-017', 'Sara Benali', 'B-105', '3.8 kg', true),
      ('C-031', 'Yassine Amrani', 'A-310', '4.5 kg', true),
      ('C-012', 'Lina Haddad', 'C-206', '3.1 kg', false),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        const PageHeading(
          title: 'Accès Casiers IoT',
          subtitle: 'Déverrouillage à distance et contrôle de pesée.',
        ),
        const SizedBox(height: 18),
        for (final item in assignedLockers)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            color: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppColors.line),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.all(14),
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.cyan.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.door_front_door_outlined,
                  color: AppColors.navy,
                ),
              ),
              title: Text(
                'Casier ${item.$1} · ${item.$2}',
                style: const TextStyle(
                  color: AppColors.navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                'Apt ${item.$3} · Charge : ${item.$4}',
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              trailing: FilledButton.tonal(
                onPressed: () => _showUnlockDialog(item.$1),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.navy,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Ouvrir'),
              ),
            ),
          ),
      ],
    );
  }

  Widget _notificationsPage() {
    final live = _live;
    if (live == null) {
      return const _OfflineNotice(
        title: 'Notifications',
        text: 'Connectez-vous avec Firebase pour recevoir vos notifications.',
      );
    }
    return DriverNotificationsView(
      data: live,
      onOpenMission: (id) => MissionDetailPage.open(
        context,
        missionId: id,
        repository: _missionRepository,
        onOpenLocker: _showUnlockDialog,
      ),
    );
  }

  Widget _profilePage() {
    final live = _live;
    if (live == null) {
      return const _OfflineNotice(
        title: 'Mon profil livreur',
        text: 'Connectez-vous avec Firebase pour voir votre profil.',
      );
    }
    return DriverProfileView(
      data: live,
      fallbackName: widget.userName ?? 'Livreur',
      showZoneCard: const DriverZoneRepository().available,
      onOpenContract: DriverContractRepository().available
          ? () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    DriverContractPage(repository: DriverContractRepository()),
              ),
            )
          : null,
      onLogout: _logout,
    );
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Déconnexion'),
        content: const Text(
          'Êtes-vous sûr de vouloir vous déconnecter ? Votre statut passera hors-ligne et vous ne recevrez plus de nouvelles missions.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Se déconnecter'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      await _tracking.stop();
      if (!mounted) return;
      setState(() => _isOnDuty = false);
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const AuthScreen()),
        (route) => false,
      );
    }
  }

  void _advanceOrderStatus(DeliveryOrder order) {
    setState(() {
      order.status = switch (order.status) {
        'À récupérer' => 'En transit',
        'En transit' => 'En lavage',
        'En lavage' => 'En transit retour',
        'En transit retour' => 'Déposé au casier',
        _ => 'Livré',
      };
    });
    _showMessage(
      'Statut de la commande ${order.id} mis à jour : ${order.status}',
    );
  }

  Future<void> _showUnlockDialog(String lockerId) async {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Déverrouiller Casier $lockerId ?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Action d’ouverture IoT envoyée au casier $lockerId.'),
            const SizedBox(height: 12),
            const Row(
              children: [
                Icon(Icons.wifi_rounded, color: AppColors.cyan, size: 18),
                SizedBox(width: 8),
                Text(
                  'Signal IoT reçu · Porte déverrouillée',
                  style: TextStyle(color: AppColors.navy, fontSize: 12),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _showMessage('Casier $lockerId déverrouillé avec succès.');
            },
            style: FilledButton.styleFrom(backgroundColor: AppColors.cyan),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
  }

  void _showMessage(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }
}

class _OfflineNotice extends StatelessWidget {
  const _OfflineNotice({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
    children: [PageHeading(title: title, subtitle: text)],
  );
}
