import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'models.dart';
import 'tour_models.dart';
import 'tour_repository.dart';

/// Az iránytűs túravezetés indítása. Igazat ad vissza, ha a vezetés elindult
/// (ilyenkor a túraképernyő bezárul), hamisat, ha a felhasználó elvetette.
typedef TourGuidanceStarter = Future<bool> Function(PubTour tour);

class PubTourScreen extends StatefulWidget {
  const PubTourScreen({
    super.key,
    required this.initialStart,
    this.sharedTourId,
    this.onStartGuidance,
  });

  final TourPoint initialStart;
  final String? sharedTourId;

  /// Ha meg van adva, a túra részletező nézetén megjelenik a
  /// "TÚRA INDÍTÁSA" gomb.
  final TourGuidanceStarter? onStartGuidance;

  @override
  State<PubTourScreen> createState() => _PubTourScreenState();
}

class _PubTourScreenState extends State<PubTourScreen> {
  final PubTourRepository _repository = PubTourRepository();
  final _nameController = TextEditingController();
  final _startNameController = TextEditingController();
  final _latitudeController = TextEditingController();
  final _longitudeController = TextEditingController();
  final _searchController = TextEditingController();

  List<PubTour> _tours = [];
  List<PubVenue> _venues = [];
  PubTour? _selectedTour;
  String _mode = 'auto';
  String? _error;
  String _venueSearch = '';
  int _radius = 5000;
  int _stopCount = 3;
  double _maxWalkingDistance = 8000;
  bool _loading = true;
  bool _loadingVenues = false;
  bool _busy = false;
  bool _creating = false;
  DateTime _startTime = DateTime.now();

  bool get _readOnly => widget.sharedTourId != null;

  @override
  void initState() {
    super.initState();
    _nameController.text = 'Kocsmatúra';
    _startNameController.text = widget.initialStart.name;
    _latitudeController.text = widget.initialStart.latitude.toStringAsFixed(6);
    _longitudeController.text = widget.initialStart.longitude.toStringAsFixed(
      6,
    );
    _startTime = DateTime.now().add(const Duration(minutes: 30));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final sharedId = widget.sharedTourId;
      if (sharedId != null) {
        _loadSharedTour(sharedId);
      } else {
        _loadTours();
      }
    });
  }

  Future<void> _chooseStartTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _startTime,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startTime),
    );
    if (time == null || !mounted) return;
    setState(() {
      _startTime = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _startNameController.dispose();
    _latitudeController.dispose();
    _longitudeController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadTours() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tours = await _repository.listTours();
      if (mounted) setState(() => _tours = tours);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadSharedTour(String id) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tour = await _repository.getTour(id);
      if (!mounted) return;
      _nameController.text = tour.name;
      setState(() {
        _selectedTour = tour;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _retryLoad() {
    final sharedId = widget.sharedTourId;
    return sharedId == null ? _loadTours() : _loadSharedTour(sharedId);
  }

  TourPoint? _formStart() {
    final latitude = double.tryParse(_latitudeController.text.trim());
    final longitude = double.tryParse(_longitudeController.text.trim());
    if (latitude == null ||
        longitude == null ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      _showMessage('Adj meg érvényes szélességi és hosszúsági koordinátát.');
      return null;
    }
    return TourPoint(
      name: _startNameController.text.trim().isEmpty
          ? 'Kiindulópont'
          : _startNameController.text.trim(),
      latitude: latitude,
      longitude: longitude,
    );
  }

  Future<void> _useCurrentLocation() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _showMessage(
          'A kiindulópont beállításához engedélyezd a helyadatokat.',
        );
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (!mounted) return;
      setState(() {
        _latitudeController.text = position.latitude.toStringAsFixed(6);
        _longitudeController.text = position.longitude.toStringAsFixed(6);
        _startNameController.text = 'Jelenlegi pozíció';
      });
      if (_mode == 'manual') await _loadNearbyVenues();
    } catch (error) {
      _showMessage('Nem sikerült lekérni a helyzetet: $error');
    }
  }

  Future<void> _loadNearbyVenues() async {
    final start = _formStart();
    if (start == null) return;
    setState(() {
      _loadingVenues = true;
      _error = null;
    });
    try {
      final venues = await _repository.nearbyVenues(
        latitude: start.latitude,
        longitude: start.longitude,
        radius: _radius,
      );
      if (mounted) setState(() => _venues = venues);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loadingVenues = false);
    }
  }

  Future<void> _createTour() async {
    final start = _formStart();
    if (start == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final tour = await _repository.createTour(
        name: _nameController.text.trim().isEmpty
            ? 'Kocsmatúra'
            : _nameController.text.trim(),
        mode: _mode,
        start: start,
        startTime: _startTime,
        radius: _radius,
        maxWalkingDistance: _maxWalkingDistance,
        stopCount: _mode == 'auto' ? _stopCount : null,
        pubIds: _mode == 'manual'
            ? _venues
                  .where((venue) => _selectedVenueIds.contains(venue.id))
                  .map((venue) => venue.id)
                  .toList()
            : const [],
      );
      if (!mounted) return;
      setState(() {
        _selectedTour = tour;
        _creating = false;
      });
      _nameController.text = tour.name;
      await _loadTours();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Set<String> get _selectedVenueIds => _creating
      ? _formSelectedIds
      : _selectedTour?.stops.map((stop) => stop.id).toSet() ?? {};

  Future<void> _openTour(PubTour tour) async {
    setState(() {
      _selectedTour = tour;
      _nameController.text = tour.name;
      _error = null;
    });
    if (!_readOnly) {
      _latitudeController.text = tour.startLocation.latitude.toString();
      _longitudeController.text = tour.startLocation.longitude.toString();
      _startNameController.text = tour.startLocation.name;
      _radius = tour.radius;
      _maxWalkingDistance = tour.maxWalkingDistance;
      await _loadTourVenues(tour);
    }
  }

  Future<void> _loadTourVenues(PubTour tour) async {
    setState(() => _loadingVenues = true);
    try {
      final venues = await _repository.nearbyVenues(
        latitude: tour.startLocation.latitude,
        longitude: tour.startLocation.longitude,
        radius: tour.radius,
      );
      if (mounted) setState(() => _venues = venues);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loadingVenues = false);
    }
  }

  Future<void> _saveStops(List<TourStop> stops) async {
    final tour = _selectedTour;
    if (tour == null || _readOnly) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await _repository.updateStops(
        tour.id,
        stops.map((stop) => stop.id).toList(),
        name: _nameController.text.trim(),
      );
      if (mounted) {
        setState(() => _selectedTour = updated);
        await _loadTours();
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString());
        try {
          final latest = await _repository.getTour(tour.id);
          if (mounted) setState(() => _selectedTour = latest);
        } catch (refreshError) {
          if (mounted) {
            setState(() => _error = '$error\nRefresh failed: $refreshError');
          }
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleStop(PubVenue venue) async {
    final tour = _selectedTour;
    if (tour == null || _readOnly || _busy) return;
    final current = [...tour.stops];
    final index = current.indexWhere((stop) => stop.id == venue.id);
    if (index >= 0) {
      current.removeAt(index);
    } else {
      current.add(
        TourStop(
          id: venue.id,
          name: venue.name,
          category: venue.category,
          latitude: venue.latitude,
          longitude: venue.longitude,
        ),
      );
    }
    await _saveStops(current);
  }

  Future<void> _recalculateRoute() async {
    final tour = _selectedTour;
    if (tour == null || _readOnly) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await _repository.recalculateRoute(tour.id);
      if (mounted) {
        setState(() => _selectedTour = updated);
        await _loadTours();
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteTour() async {
    final tour = _selectedTour;
    if (tour == null || _readOnly) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Túra törlése?'),
        content: Text('Biztosan törlöd ezt: ${tour.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Mégse'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Törlés'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _repository.deleteTour(tour.id);
      if (!mounted) return;
      setState(() {
        _selectedTour = null;
        _creating = false;
      });
      await _loadTours();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareTour(PubTour tour) async {
    try {
      final uri = _repository.shareUri(tour.id);
      await Clipboard.setData(ClipboardData(text: uri.toString()));
      _showMessage('Megosztható link a vágólapra másolva.');
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  Future<void> _startGuidance(PubTour tour) async {
    final starter = widget.onStartGuidance;
    if (starter == null || tour.stops.isEmpty) return;
    final started = await starter(tour);
    if (started && mounted) Navigator.of(context).pop();
  }

  void _startCreating() {
    setState(() {
      _selectedTour = null;
      _creating = true;
      _error = null;
      _mode = 'auto';
      _nameController.text = 'Kocsmatúra';
      _startNameController.text = widget.initialStart.name;
      _latitudeController.text = widget.initialStart.latitude.toStringAsFixed(
        6,
      );
      _longitudeController.text = widget.initialStart.longitude.toStringAsFixed(
        6,
      );
      _radius = 5000;
      _stopCount = 3;
      _maxWalkingDistance = 8000;
      _startTime = DateTime.now().add(const Duration(minutes: 30));
      _formSelectedIds.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = _selectedTour != null
        ? _selectedTour!.name
        : _creating
        ? 'Túra létrehozása'
        : 'Kocsmatúrák';
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_selectedTour == null && !_creating && !_readOnly)
            IconButton(
              tooltip: 'Új túra',
              onPressed: _startCreating,
              icon: const Icon(Icons.add),
            ),
          if (_selectedTour != null && !_readOnly)
            IconButton(
              tooltip: 'Megosztás',
              onPressed: () => _shareTour(_selectedTour!),
              icon: const Icon(Icons.ios_share),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _selectedTour != null
          ? _buildTourDetail(_selectedTour!)
          : _creating
          ? _buildCreateForm()
          : _buildTourList(),
    );
  }

  Widget _buildTourList() {
    if (_error != null && _tours.isEmpty) return _errorPanel(_error!);
    if (_tours.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.route, size: 52, color: Color(0xFFD95D39)),
              const SizedBox(height: 12),
              const Text('Még nincs elmentett kocsmatúrád.'),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _startCreating,
                icon: const Icon(Icons.add),
                label: const Text('ÚJ KOCSMATÚRA'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ],
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadTours,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) _inlineError(_error!),
          ..._tours.map(
            (tour) => Card(
              child: ListTile(
                leading: const Icon(Icons.route, color: Color(0xFFD95D39)),
                title: Text(tour.name),
                subtitle: Text(
                  '${tour.stops.length} megálló · ${_formatDistance(tour.route.totalDistance)} · ${_formatDuration(tour.route.totalDuration)}',
                ),
                onTap: () => _openTour(tour),
                trailing: IconButton(
                  tooltip: 'Megosztható link másolása',
                  onPressed: () => _shareTour(tour),
                  icon: const Icon(Icons.ios_share),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _startCreating,
            icon: const Icon(Icons.add),
            label: const Text('ÚJ KOCSMATÚRA'),
          ),
        ],
      ),
    );
  }

  Widget _buildCreateForm() {
    final start = _formStartSilently();
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
      children: [
        _sectionTitle('1. MÓD'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
              value: 'auto',
              label: Text('Automata'),
              icon: Icon(Icons.auto_awesome),
            ),
            ButtonSegment(
              value: 'manual',
              label: Text('Kézi'),
              icon: Icon(Icons.touch_app),
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (selection) {
            setState(() => _mode = selection.first);
            if (_mode == 'manual') _loadNearbyVenues();
          },
        ),
        const SizedBox(height: 18),
        _sectionTitle('2. TÚRA ADATAI'),
        TextField(
          controller: _nameController,
          decoration: const InputDecoration(labelText: 'Túra neve'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _startNameController,
          decoration: const InputDecoration(labelText: 'Kiindulópont neve'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _latitudeController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(labelText: 'Szélesség'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _longitudeController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(labelText: 'Hosszúság'),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _useCurrentLocation,
            icon: const Icon(Icons.my_location),
            label: const Text('JELENLEGI HELYZET'),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.schedule),
          title: const Text('Indulás tervezett ideje'),
          subtitle: Text(
            '${_startTime.year}-${_startTime.month.toString().padLeft(2, '0')}-${_startTime.day.toString().padLeft(2, '0')} ${_formatTime(_startTime)}',
          ),
          trailing: const Icon(Icons.edit_calendar),
          onTap: _chooseStartTime,
        ),
        _sliderSetting(
          label: 'Keresési sugár',
          value: _radius.toDouble(),
          min: 1000,
          max: 20000,
          divisions: 19,
          display: '${(_radius / 1000).toStringAsFixed(0)} km',
          onChanged: (value) => setState(() => _radius = value.round()),
        ),
        if (_mode == 'auto')
          _sliderSetting(
            label: 'Megállók száma',
            value: _stopCount.toDouble(),
            min: 3,
            max: 8,
            divisions: 5,
            display: '$_stopCount',
            onChanged: (value) => setState(() => _stopCount = value.round()),
          ),
        _sliderSetting(
          label: 'Maximális gyalogtáv',
          value: _maxWalkingDistance,
          min: 2000,
          max: 30000,
          divisions: 28,
          display: '${(_maxWalkingDistance / 1000).toStringAsFixed(0)} km',
          onChanged: (value) => setState(() => _maxWalkingDistance = value),
        ),
        if (_mode == 'manual') ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _sectionTitle('3. KOCSMÁK KIVÁLASZTÁSA')),
              IconButton(
                tooltip: 'Kocsmák frissítése',
                onPressed: _loadingVenues ? null : _loadNearbyVenues,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          TextField(
            controller: _searchController,
            onChanged: (value) => setState(() => _venueSearch = value),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Keresés a közeli kocsmák között',
            ),
          ),
          const SizedBox(height: 10),
          if (start != null)
            SizedBox(height: 230, child: _tourMap(start, const [], true)),
          if (_loadingVenues)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_venues.isEmpty)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Nincs találat. Próbálj nagyobb sugarat vagy frissítést.',
              ),
            )
          else
            ..._filteredVenues().take(30).map(_venuePickerTile),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          _inlineError(_error!),
        ],
        const SizedBox(height: 16),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: _busy || (_mode == 'manual' && _selectedVenueIds.isEmpty)
                ? null
                : _createTour,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.route),
            label: Text(_busy ? 'KÉSZÜL...' : 'TÚRA LÉTREHOZÁSA'),
          ),
        ),
      ],
    );
  }

  TourPoint? _formStartSilently() {
    final latitude = double.tryParse(_latitudeController.text.trim());
    final longitude = double.tryParse(_longitudeController.text.trim());
    if (latitude == null ||
        longitude == null ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      return null;
    }
    return TourPoint(
      latitude: latitude,
      longitude: longitude,
      name: _startNameController.text,
    );
  }

  List<PubVenue> _filteredVenues() {
    final query = _venueSearch.trim().toLowerCase();
    if (query.isEmpty) return _venues;
    return _venues
        .where(
          (venue) =>
              venue.name.toLowerCase().contains(query) ||
              venue.category.toLowerCase().contains(query),
        )
        .toList();
  }

  Widget _venuePickerTile(PubVenue venue) {
    final selected = _selectedVenueIds.contains(venue.id);
    return Card(
      child: ListTile(
        dense: true,
        leading: Icon(
          selected ? Icons.check_circle : Icons.local_bar,
          color: selected ? const Color(0xFFD95D39) : null,
        ),
        title: Text(venue.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(venue.category),
        trailing: IconButton(
          tooltip: selected ? 'Eltávolítás' : 'Hozzáadás',
          onPressed: _busy
              ? null
              : () {
                  setState(() {
                    if (selected) {
                      _formSelectedIds.remove(venue.id);
                    } else {
                      _formSelectedIds.add(venue.id);
                    }
                  });
                },
          icon: Icon(
            selected ? Icons.remove_circle_outline : Icons.add_circle_outline,
          ),
        ),
      ),
    );
  }

  final Set<String> _formSelectedIds = {};

  Widget _buildTourDetail(PubTour tour) {
    final center = TourPoint(
      name: tour.startLocation.name,
      latitude: tour.startLocation.latitude,
      longitude: tour.startLocation.longitude,
    );
    final selected = tour.stops;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        if (_error != null) _inlineError(_error!),
        if (!_readOnly)
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Túra neve'),
            onSubmitted: (_) => _saveStops(tour.stops),
          )
        else
          Text(tour.name, style: Theme.of(context).textTheme.titleLarge),
        if (widget.onStartGuidance != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 56,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD95D39),
                foregroundColor: Colors.white,
              ),
              onPressed: tour.stops.isEmpty ? null : () => _startGuidance(tour),
              icon: const Icon(Icons.explore),
              label: const Text(
                'TÚRA INDÍTÁSA',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.4,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Az iránytű végigvezet a megállókon, egyesével.',
            style: TextStyle(fontSize: 12, color: Color(0xFF9A9A9A)),
          ),
        ],
        const SizedBox(height: 12),
        _tourMap(center, selected, !_readOnly),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _statChip(
              Icons.route,
              '${_formatDistance(tour.route.totalDistance)} total',
            ),
            _statChip(
              Icons.schedule,
              _formatDuration(tour.route.totalDuration),
            ),
            _statChip(Icons.place, '${tour.stops.length} megálló'),
          ],
        ),
        if (tour.route.warning != null) ...[
          const SizedBox(height: 10),
          _warning(tour.route.warning!),
        ],
        const SizedBox(height: 16),
        _sectionTitle('MEGÁLLÓK SORRENDBEN'),
        if (_readOnly)
          ...tour.stops.asMap().entries.map(
            (entry) => _stopTile(entry.key, entry.value, tour),
          )
        else
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: tour.stops.length,
            onReorderItem: (oldIndex, newIndex) {
              final reordered = [...tour.stops];
              final stop = reordered.removeAt(oldIndex);
              reordered.insert(newIndex, stop);
              _saveStops(reordered);
            },
            itemBuilder: (context, index) => _stopTile(
              index,
              tour.stops[index],
              tour,
              key: ValueKey(tour.stops[index].id),
            ),
          ),
        if (!_readOnly) ...[
          const SizedBox(height: 14),
          _sectionTitle('KOCSMÁK HOZZÁADÁSA'),
          TextField(
            onChanged: (value) => setState(() => _venueSearch = value),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Keresés a környék kocsmái között',
            ),
          ),
          const SizedBox(height: 8),
          if (_loadingVenues)
            const Center(child: CircularProgressIndicator())
          else
            ..._filteredVenues()
                .where((venue) => !_selectedVenueIds.contains(venue.id))
                .take(20)
                .map(
                  (venue) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.add_circle_outline),
                    title: Text(venue.name),
                    subtitle: Text(venue.category),
                    onTap: () => _toggleStop(venue),
                  ),
                ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _recalculateRoute,
                icon: const Icon(Icons.refresh),
                label: const Text('ÚTVONAL ÚJRASZÁMÍTÁSA'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _deleteTour,
                icon: const Icon(Icons.delete_outline),
                label: const Text('TÖRLÉS'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _stopTile(int index, TourStop stop, PubTour tour, {Key? key}) {
    final nextLeg = tour.route.legs.length > index
        ? tour.route.legs[index]
        : null;
    final arrival = stop.estimatedArrival;
    return Card(
      key: key,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFD95D39),
          child: Text('${index + 1}'),
        ),
        title: Text(stop.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            if (nextLeg != null)
              'Előző szakasz: ${_formatDistance(nextLeg.distance)} · ${_formatDuration(nextLeg.duration)}',
            if (arrival != null) 'Érkezés: ${_formatTime(arrival)}',
          ].join('\n'),
        ),
        isThreeLine: nextLeg != null && arrival != null,
        trailing: _readOnly
            ? null
            : IconButton(
                tooltip: 'Eltávolítás',
                onPressed: _busy ? null : () => _removeStop(stop),
                icon: const Icon(Icons.remove_circle_outline),
              ),
      ),
    );
  }

  Future<void> _removeStop(TourStop stop) async {
    final tour = _selectedTour;
    if (tour == null || tour.stops.length <= 1) {
      _showMessage('A túrához legalább egy megálló szükséges.');
      return;
    }
    await _saveStops(tour.stops.where((item) => item.id != stop.id).toList());
  }

  Widget _tourMap(TourPoint start, List<TourStop> stops, bool editable) {
    final tour = _selectedTour;
    final routePoints =
        tour?.route.coordinates
            .map((point) => LatLng(point.latitude, point.longitude))
            .toList() ??
        <LatLng>[];
    final markers = <Marker>[
      Marker(
        point: LatLng(start.latitude, start.longitude),
        width: 34,
        height: 34,
        child: const Icon(Icons.flag, color: Colors.amber, size: 30),
      ),
      ...stops.asMap().entries.map(
        (entry) => Marker(
          point: LatLng(entry.value.latitude, entry.value.longitude),
          width: 38,
          height: 38,
          child: Container(
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFD95D39),
              shape: BoxShape.circle,
            ),
            child: Text(
              '${entry.key + 1}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ),
      if (editable)
        ..._filteredVenues()
            .where((venue) => !stops.any((stop) => stop.id == venue.id))
            .take(60)
            .map(
              (venue) => Marker(
                point: LatLng(venue.latitude, venue.longitude),
                width: 32,
                height: 32,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: 'Hozzáadás: ${venue.name}',
                  onPressed: _creating
                      ? () {
                          setState(() {
                            _formSelectedIds.add(venue.id);
                            _selectedTour = null;
                          });
                        }
                      : () => _toggleStop(venue),
                  icon: const Icon(
                    Icons.local_bar,
                    color: Color(0xFFD95D39),
                    size: 26,
                  ),
                ),
              ),
            ),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 270,
        child: Stack(
          children: [
            FlutterMap(
              options: MapOptions(
                initialCenter: LatLng(start.latitude, start.longitude),
                initialZoom: 14,
                minZoom: 3,
                maxZoom: 19,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'pub_captain',
                ),
                if (routePoints.length > 1)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: routePoints,
                        color: const Color(0xFFD95D39),
                        strokeWidth: 5,
                      ),
                    ],
                  ),
                MarkerLayer(markers: markers),
              ],
            ),
            const Positioned(
              right: 5,
              bottom: 3,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.black54),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  child: Text('© OpenStreetMap', style: TextStyle(fontSize: 9)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String label) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      label,
      style: const TextStyle(
        color: Color(0xFFD95D39),
        fontWeight: FontWeight.w900,
        letterSpacing: 1.1,
        fontSize: 11,
      ),
    ),
  );

  Widget _sliderSetting({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String display,
    required ValueChanged<double> onChanged,
  }) => Column(
    children: [
      Row(
        children: [
          Expanded(child: Text(label)),
          Text(display, style: const TextStyle(color: Color(0xFFD95D39))),
        ],
      ),
      Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        onChanged: onChanged,
      ),
    ],
  );

  Widget _statChip(IconData icon, String label) => Chip(
    avatar: Icon(icon, size: 16),
    label: Text(label),
    visualDensity: VisualDensity.compact,
  );

  Widget _warning(String message) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.amber.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
    ),
    child: Text(message, style: const TextStyle(color: Colors.amber)),
  );

  Widget _inlineError(String message) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.redAccent.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(message, style: const TextStyle(color: Colors.redAccent)),
  );

  Widget _errorPanel(String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off, size: 44, color: Colors.redAccent),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _retryLoad,
            icon: const Icon(Icons.refresh),
            label: const Text('ÚJRAPRÓBÁLÁS'),
          ),
        ],
      ),
    ),
  );

  String _formatDistance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.round()} m';

  String _formatDuration(double seconds) {
    final minutes = (seconds / 60).round();
    if (minutes < 60) return '$minutes perc';
    return '${minutes ~/ 60} ó ${minutes % 60} p';
  }

  String _formatTime(DateTime time) {
    final local = time.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}
