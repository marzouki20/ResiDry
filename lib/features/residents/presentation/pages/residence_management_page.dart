import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/resident_management_models.dart';
import '../../data/resident_management_store.dart';
import '../../data/reverse_geocoding_service.dart';
import 'residence_form_validation.dart';

class ResidenceManagementPage extends StatefulWidget {
  const ResidenceManagementPage({super.key, this.onDataChanged});

  final Future<void> Function()? onDataChanged;
  @override
  State<ResidenceManagementPage> createState() =>
      _ResidenceManagementPageState();
}

class _ResidenceManagementPageState extends State<ResidenceManagementPage> {
  final _search = TextEditingController();
  List<ManagedResidence> _residences = const [];
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await ResidentManagementStore.listResidences();
      if (mounted) setState(() => _residences = values);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final values = _residences
        .where(
          (item) =>
              query.isEmpty ||
              item.name.toLowerCase().contains(query) ||
              item.city.toLowerCase().contains(query),
        )
        .toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  decoration: const InputDecoration(
                    labelText: 'Search residences',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: () => _edit(),
                icon: const Icon(Icons.add),
                tooltip: 'Add residence',
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null)
            _message(
              ResidentManagementStore.describeError(
                'Loading residences',
                _error!,
              ),
              TextButton(onPressed: _load, child: const Text('Try again')),
            )
          else if (values.isEmpty)
            const _EmptyMessage('No residences found.')
          else ...[
            _OverviewMap(residences: values, onSelected: _details),
            const SizedBox(height: 12),
            ...values.map(
              (item) => Card(
                child: ListTile(
                  onTap: () => _details(item),
                  title: Text(item.name),
                  subtitle: Text(
                    '${item.address}\n${item.city} · Capacity ${item.capacity}',
                  ),
                  isThreeLine: true,
                  trailing: PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'edit') _edit(item);
                      if (value == 'delete') _delete(item);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _details(ManagedResidence item) => showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(item.name),
      content: Text(
        '${item.address}\n${item.city}\nCapacity: ${item.capacity}\nCoordinates: ${item.latitude.toStringAsFixed(6)}, ${item.longitude.toStringAsFixed(6)}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Future<void> _edit([ManagedResidence? item]) async {
    var occupants = 0;
    if (item != null) {
      try {
        occupants = await ResidentManagementStore.occupancyForResidence(
          item.id,
        );
      } catch (error) {
        if (mounted) {
          _message(
            ResidentManagementStore.describeError(
              'Loading residence occupancy',
              error,
            ),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ResidenceForm(
        residence: item,
        occupants: occupants,
        onSave: ResidentManagementStore.saveResidence,
      ),
    );
    if (saved == true && mounted) {
      try {
        if (mounted) {
          _message('Residence saved.');
          await _load();
          await widget.onDataChanged?.call();
        }
      } catch (error) {
        if (mounted) _message('Could not refresh residences: $error');
      }
    }
  }

  Future<void> _delete(ManagedResidence item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete residence?'),
        content: Text('Delete ${item.name}? Apartments must be removed first.'),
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
    if (confirmed != true) return;
    try {
      await ResidentManagementStore.deleteResidence(item.id);
      if (mounted) {
        _message('Residence deleted.');
        await _load();
        await widget.onDataChanged?.call();
      }
    } catch (error) {
      if (mounted) _message('Could not delete residence: $error');
    }
  }

  Widget _message(String text, [Widget? action]) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      children: [
        Text(text, textAlign: TextAlign.center),
        ?action,
      ],
    ),
  );
}

class _OverviewMap extends StatelessWidget {
  const _OverviewMap({required this.residences, required this.onSelected});
  final List<ManagedResidence> residences;
  final ValueChanged<ManagedResidence> onSelected;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 260,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: FlutterMap(
        options: MapOptions(
          initialCenter: LatLng(
            residences.first.latitude,
            residences.first.longitude,
          ),
          initialZoom: 12,
        ),
        children: [
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.residry.app',
          ),
          MarkerLayer(
            markers: residences
                .map(
                  (item) => Marker(
                    point: LatLng(item.latitude, item.longitude),
                    width: 48,
                    height: 48,
                    child: GestureDetector(
                      onTap: () => onSelected(item),
                      child: const Icon(
                        Icons.location_on,
                        color: AppColors.coral,
                        size: 40,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const RichAttributionWidget(
            attributions: [TextSourceAttribution('OpenStreetMap contributors')],
          ),
        ],
      ),
    ),
  );
}

class _ResidenceForm extends StatefulWidget {
  const _ResidenceForm({
    this.residence,
    required this.occupants,
    required this.onSave,
  });
  final ManagedResidence? residence;
  final int occupants;
  final Future<ManagedResidence> Function(ManagedResidence residence) onSave;
  @override
  State<_ResidenceForm> createState() => _ResidenceFormState();
}

class _ResidenceFormState extends State<_ResidenceForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.residence?.name);
  late final _address = TextEditingController(text: widget.residence?.address);
  late final _city = TextEditingController(text: widget.residence?.city);
  late final _capacity = TextEditingController(
    text: widget.residence?.capacity.toString(),
  );
  final _geocoder = ReverseGeocodingService();
  LatLng? _point;
  bool _geocoding = false;
  bool _saving = false;
  String? _geocodingError;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    final item = widget.residence;
    if (item != null) _point = LatLng(item.latitude, item.longitude);
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _city.dispose();
    _capacity.dispose();
    _geocoder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.residence == null ? 'Add residence' : 'Edit residence'),
    content: SizedBox(
      width: 480,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field(_name, 'Name', validator: validateResidenceName),
              _field(_address, 'Address', validator: validateResidenceAddress),
              _field(_city, 'City', validator: validateResidenceCity),
              _field(
                _capacity,
                'Capacity',
                keyboard: TextInputType.number,
                validator: (value) => validateResidenceCapacity(
                  value,
                  occupants: widget.occupants,
                ),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              if (_saveError != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _saveError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              SizedBox(
                height: 220,
                child: FlutterMap(
                  options: MapOptions(
                    initialCenter: _point ?? const LatLng(36.8065, 10.1815),
                    initialZoom: 12,
                    onTap: (_, point) => _selectPoint(point),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.residry.app',
                    ),
                    if (_point != null)
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: _point!,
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
              const SizedBox(height: 8),
              if (_geocoding)
                const Align(
                  alignment: Alignment.centerLeft,
                  child: LinearProgressIndicator(),
                ),
              if (_geocodingError != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _geocodingError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _point == null
                      ? 'Tap the map to select coordinates.'
                      : 'Coordinates: ${_point!.latitude.toStringAsFixed(6)}, ${_point!.longitude.toStringAsFixed(6)}',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving || _geocoding ? null : _save,
        child: _saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Save'),
      ),
    ],
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboard,
    String? Function(String?)? validator,
    List<TextInputFormatter>? inputFormatters,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      keyboardType: keyboard,
      inputFormatters: inputFormatters,
      decoration: InputDecoration(labelText: label),
      validator: validator,
    ),
  );
  Future<void> _selectPoint(LatLng point) async {
    setState(() {
      _point = point;
      _geocoding = true;
      _geocodingError = null;
    });
    try {
      final result = await _geocoder.reverse(point);
      if (!mounted) return;
      setState(() {
        _address.text = result.address;
        _city.text = result.city;
        _geocoding = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _geocoding = false;
        _geocodingError = 'Could not find an address for this location: $error';
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final point = _point;
    final valid = _formKey.currentState?.validate() ?? false;
    if (!valid || point == null) {
      if (point == null) {
        setState(() => _geocodingError = 'Select a location on the map.');
      }
      return;
    }
    if (point.latitude < -90 ||
        point.latitude > 90 ||
        point.longitude < -180 ||
        point.longitude > 180) {
      setState(() => _geocodingError = 'The selected coordinates are invalid.');
      return;
    }
    final capacity = int.parse(_capacity.text.trim());
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.onSave(
        ManagedResidence(
          id: widget.residence?.id ?? '',
          name: _name.text.trim(),
          address: _address.text.trim(),
          city: _city.text.trim(),
          capacity: capacity,
          latitude: point.latitude,
          longitude: point.longitude,
          status: widget.residence == null
              ? 'active'
              : widget.residence?.status,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = ResidentManagementStore.describeError(
            'Saving residence',
            error,
          );
        });
      }
    }
  }
}

class _EmptyMessage extends StatelessWidget {
  const _EmptyMessage(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Text(text, textAlign: TextAlign.center),
  );
}
