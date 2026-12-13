import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_device_compass/flutter_device_compass.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backend_repository.dart';
import 'browser_haptic_stub.dart'
    if (dart.library.html) 'browser_haptic_web.dart';
import 'browser_compass_stub.dart'
    if (dart.library.html) 'browser_compass_web.dart';
import 'models.dart';
import 'osm_repository.dart';
import 'tour_guidance.dart';
import 'tour_models.dart';
import 'tour_screen.dart';
import 'venue_repository.dart';

void main() => runApp(const PubCaptainApp());

class PubCaptainApp extends StatelessWidget {
  const PubCaptainApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PubCaptain',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0D0D0D),
        colorScheme: const ColorScheme.dark(
          surface: Color(0xFF1A1A1A),
          primary: Color(0xFFD95D39),
          secondary: Color(0xFFD95D39),
        ),
      ),
      home: const PubCaptainHome(),
    );
  }
}

class PubCaptainHome extends StatefulWidget {
  const PubCaptainHome({super.key});
  @override
  State<PubCaptainHome> createState() => _PubCaptainHomeState();
}

class _PubCaptainHomeState extends State<PubCaptainHome>
    with SingleTickerProviderStateMixin {
  final VenueRepository _repository = kIsWeb
      ? PubCaptainBackendRepository()
      : OsmOverpassVenueRepository();
  final TextEditingController _cityController = TextEditingController();
  Timer? _debounce;
  StreamSubscription<Position>? _positionSubscription;
  StreamSubscription<CompassEvent>? _compassSubscription;

  PubCity? _city;
  Position? _position;
  PubVenue? _target;
  final List<PubVenue> _venues = [];
  List<PubCity> _cityMatches = [];
  double _heading = 0;
  bool _metric = true;
  bool _permissionGranted = false;
  bool _loadingVenues = false;
  String? _venueError;
  bool _autoDetecting = false;
  bool _arrived = false;
  bool _hasNotifiedArrival = false;
  bool _browserCompassListening = false;

  // Iránytűs túravezetés
  final TourGuidanceStorage _guidanceStorage = const TourGuidanceStorage();
  TourGuidanceSession? _session;
  String? _arrivalPromptKey;

  late final AnimationController _snowController;
  late final bool _isWinterSeason;

  static const _quickCities = <PubCity>[
    PubCity(name: 'Budapest', latitude: 47.4979, longitude: 19.0402),
    PubCity(name: 'Szeged', latitude: 46.2530, longitude: 20.1414),
    PubCity(name: 'Debrecen', latitude: 47.5316, longitude: 21.6273),
    PubCity(name: 'Pécs', latitude: 46.0727, longitude: 18.2323),
    PubCity(name: 'Győr', latitude: 47.6875, longitude: 17.6504),
  ];

  DateTime? _lastAlignedHaptic;

  AppearanceMode _appearanceMode = AppearanceMode.pirate;

  @override
  void initState() {
    super.initState();
    final month = DateTime.now().month;
    _isWinterSeason = month == 12 || month <= 2;
    _snowController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    if (_isWinterSeason) _snowController.repeat();
    if (!kIsWeb) _subscribeCompass();
    _loadPreferences();
    final sharedTourId = kIsWeb ? Uri.base.queryParameters['tour'] : null;
    if (sharedTourId != null && sharedTourId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openPubTour(sharedTourId: sharedTourId);
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _offerResumeGuidance();
      });
    }
  }

  @override
  void dispose() {
    _snowController.dispose();
    _debounce?.cancel();
    _positionSubscription?.cancel();
    _compassSubscription?.cancel();
    _cityController.dispose();
    super.dispose();
  }

  void _subscribeCompass() {
    final stream = FlutterCompass.events;
    if (stream == null) return;
    _compassSubscription = stream.listen((event) {
      final heading = event.heading;
      if (heading != null && heading.isFinite) {
        _updateHeading(heading);
      }
    });
  }

  void _onCityQueryChanged(String value) {
    _debounce?.cancel();
    if (value.trim().length < 2) {
      setState(() => _cityMatches = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 700), () async {
      final matches = await _repository.searchCities(value.trim());
      if (mounted) setState(() => _cityMatches = matches);
    });
  }

  void _selectCity(PubCity city) {
    setState(() {
      _city = city;
      _cityController.text = city.name;
      _cityMatches = [];
    });
  }

  Future<void> _autoDetectCity() async {
    setState(() => _autoDetecting = true);
    if (kIsWeb) {
      await requestBrowserCompassPermission();
      _startBrowserCompass();
    }
    try {
      await _ensureLocationPermission();
      if (_position == null) return;
      final city = await _repository.reverseCity(
        _position!.latitude,
        _position!.longitude,
      );
      if (city != null) _selectCity(city);
    } finally {
      if (mounted) setState(() => _autoDetecting = false);
    }
  }

  Future<bool> _ensureLocationPermission() async {
    if (kIsWeb) {
      await requestBrowserCompassPermission();
      LocationPermission location = await Geolocator.checkPermission();
      if (location == LocationPermission.denied) {
        location = await Geolocator.requestPermission();
      }
      final granted =
          location == LocationPermission.whileInUse ||
          location == LocationPermission.always;
      if (!granted) {
        setState(() => _permissionGranted = false);
        return false;
      }
      await Permission.location.request();
    } else {
      final status = await Permission.locationWhenInUse.request();
      LocationPermission location = await Geolocator.checkPermission();
      if (location == LocationPermission.denied) {
        location = await Geolocator.requestPermission();
      }
      if (!status.isGranted ||
          (location != LocationPermission.whileInUse &&
              location != LocationPermission.always)) {
        setState(() => _permissionGranted = false);
        return false;
      }
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      setState(() {
        _position = position;
        _permissionGranted = true;
        if (_city != null) {
          _city = PubCity(
            name: _city!.name,
            latitude: position.latitude,
            longitude: position.longitude,
          );
        }
      });
    } catch (_) {
      setState(() => _permissionGranted = false);
      return false;
    }
    _positionSubscription?.cancel();
    _positionSubscription =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 2,
          ),
        ).listen((value) {
          if (!mounted) return;
          setState(() {
            _position = value;
            _updateArrival();
          });
        });
    return true;
  }

  void _startBrowserCompass() {
    if (!kIsWeb || _browserCompassListening) return;
    _browserCompassListening = true;
    listenForBrowserHeading((heading) {
      if (mounted) setState(() => _heading = heading);
    });
  }

  Future<void> _grantAndEnter() async {
    if (_city == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('SELECT A CITY TO CONTINUE')),
      );
      return;
    }

    final granted = await _ensureLocationPermission();
    if (!mounted) return;
    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('LOCATION & COMPASS ACCESS IS REQUIRED')),
      );
      return;
    }
    if (!kIsWeb) {
      final hasSensors = await FlutterCompass.hasSensors;
      if (hasSensors == false) {
        // Guidance remains usable with GPS bearing and a 0° fallback heading.
      }
    } else {
      _startBrowserCompass();
    }
    setState(() {});
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (mounted && _session == null) await _openPubSheet();
  }

  void _openPubTour({String? sharedTourId}) {
    final start = _position;
    final city = _city ?? _quickCities.first;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PubTourScreen(
          initialStart: TourPoint(
            name: start == null ? city.name : 'Current location',
            latitude: start?.latitude ?? city.latitude,
            longitude: start?.longitude ?? city.longitude,
          ),
          sharedTourId: sharedTourId,
          onStartGuidance: _startGuidance,
        ),
      ),
    );
  }

  Future<void> _fetchVenues({bool forceRefresh = false}) async {
    if (_city == null) return;
    if (_venues.isNotEmpty && !forceRefresh) return;
    setState(() {
      _loadingVenues = true;
      _venueError = null;
    });
    try {
      final venues = await _repository.fetchNearbyVenues(_city!);
      _venues
        ..clear()
        ..addAll(_sortVenues(venues));
      if (venues.isEmpty) {
        _venueError = 'NO PUBS FOUND WITHIN 5 KM';
      }
    } catch (_) {
      _venueError = 'VENUE SERVICE UNAVAILABLE — TRY REFRESH';
    } finally {
      if (mounted) setState(() => _loadingVenues = false);
    }
  }

  List<PubVenue> _sortVenues(List<PubVenue> venues) {
    final position = _position;
    if (position == null) return venues;
    venues.sort(
      (a, b) =>
          Geolocator.distanceBetween(
            position.latitude,
            position.longitude,
            a.latitude,
            a.longitude,
          ).compareTo(
            Geolocator.distanceBetween(
              position.latitude,
              position.longitude,
              b.latitude,
              b.longitude,
            ),
          ),
    );
    return venues;
  }

  Future<void> _openPubSheet() async {
    await _fetchVenues();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _VenueSheet(
        city: _city!,
        venues: _venues,
        position: _position,
        loading: _loadingVenues,
        error: _venueError,
        onRefresh: () async {
          await _fetchVenues(forceRefresh: true);
          setState(() {});
        },
        onChangeCity: () {
          Navigator.pop(context);
          setState(() {
            _target = null;
            _city = null;
            _permissionGranted = false;
          });
        },
        onSelect: (venue) {
          setState(() {
            _target = venue;
            _arrived = false;
            _hasNotifiedArrival = false;
          });
          _updateArrival();
          if (!kIsWeb) HapticFeedback.lightImpact();
          Navigator.pop(context);
        },
        surfaceColor: _modeSurface,
      ),
    );
  }

  double get _distanceMeters {
    if (_position == null || _target == null) return 0;
    return Geolocator.distanceBetween(
      _position!.latitude,
      _position!.longitude,
      _target!.latitude,
      _target!.longitude,
    );
  }

  double get _bearing {
    if (_position == null || _target == null) return 0;
    return (Geolocator.bearingBetween(
                  _position!.latitude,
                  _position!.longitude,
                  _target!.latitude,
                  _target!.longitude,
                ) %
                360 +
            360) %
        360;
  }

  void _updateArrival() {
    if (_target == null) return;
    final distance = _distanceMeters;
    final arrived = isWithinArrivalRange(distance);
    if (arrived != _arrived) setState(() => _arrived = arrived);
    if (arrived && !_hasNotifiedArrival) {
      _hasNotifiedArrival = true;
      if (!kIsWeb) HapticFeedback.heavyImpact();
    }
    // A megerősítő kérdés újra feltehető, ha elhagyták a megálló környékét.
    if (distance > kArrivalThresholdMeters * 3) _arrivalPromptKey = null;
    if (arrived && (_session?.isNavigating ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _promptArrival());
    }
  }

  String _formatDistance(double meters) {
    if (!_metric) {
      if (meters >= 1609.344) {
        return '${(meters / 1609.344).toStringAsFixed(1)}mi';
      }
      return '${(meters * 3.28084).round()}ft';
    }
    if (meters >= 1000) return '${(meters / 1000).toStringAsFixed(1)}km';
    return '${meters.round()}m';
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final modeIndex = prefs.getInt('appearance_mode') ?? 0;
    setState(() {
      _appearanceMode = AppearanceMode.values[modeIndex];
    });
    _refreshSnowAnimation();
  }

  void _refreshSnowAnimation() {
    if (_isWinterSeason && _appearanceMode == AppearanceMode.modern) {
      if (!_snowController.isAnimating) _snowController.repeat();
    } else {
      _snowController.stop();
    }
  }

  Future<void> _setAppearanceMode(AppearanceMode mode) async {
    setState(() => _appearanceMode = mode);
    _refreshSnowAnimation();
    await _savePreferences();
  }

  Color get _modeBackground => _appearanceMode == AppearanceMode.pirate
      ? const Color(0xFF21170F)
      : const Color(0xFF0D0D0D);
  Color get _modeOuterBackground => _appearanceMode == AppearanceMode.pirate
      ? const Color(0xFF17100B)
      : const Color(0xFF080808);
  Color get _modeSurface => _appearanceMode == AppearanceMode.pirate
      ? const Color(0xFF302318)
      : const Color(0xFF1A1A1A);

  Future<void> _savePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('appearance_mode', _appearanceMode.index);
  }

  Future<void> _showAppearanceMenu() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF111111),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'APPEARANCE',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _AppearanceCard(
                      title: 'PIRATE COMPASS',
                      subtitle: 'Brass & parchment',
                      icon: Icons.explore_rounded,
                      selected: _appearanceMode == AppearanceMode.pirate,
                      onTap: () async {
                        await _setAppearanceMode(AppearanceMode.pirate);
                        setSheetState(() {});
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _AppearanceCard(
                      title: 'MODERN DARK',
                      subtitle: 'Find My arrow',
                      icon: Icons.navigation_rounded,
                      selected: _appearanceMode == AppearanceMode.modern,
                      onTap: () async {
                        await _setAppearanceMode(AppearanceMode.modern);
                        setSheetState(() {});
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final Widget body;
    if (session != null && session.isFinished) {
      body = _buildTourFinished(session);
    } else if (_city == null || !_permissionGranted) {
      body = _buildOnboarding();
    } else {
      body = _buildCompass();
    }
    final screen = SafeArea(child: body);
    final frame = Scaffold(
      backgroundColor: _modeBackground,
      body: _isWinterSeason && _appearanceMode == AppearanceMode.modern
          ? Stack(
              fit: StackFit.expand,
              children: [
                screen,
                IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _snowController,
                    builder: (context, child) => CustomPaint(
                      painter: SeasonalSnowPainter(
                        progress: _snowController.value,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : screen,
    );
    if (!kIsWeb) return frame;
    return DecoratedBox(
      decoration: BoxDecoration(color: _modeOuterBackground),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430, maxHeight: 900),
          child: ClipRect(child: frame),
        ),
      ),
    );
  }

  Widget _buildOnboarding() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 38),
          Center(
            child: Column(
              children: [
                Container(
                  width: 74,
                  height: 74,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFD95D39),
                      width: 2,
                    ),
                  ),
                  child: const Icon(
                    Icons.near_me_rounded,
                    color: Color(0xFFD95D39),
                    size: 38,
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'PUBCAPTAIN',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    letterSpacing: 4,
                    fontSize: 21,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'TACTICAL PUB NAVIGATION',
                  style: TextStyle(
                    color: Color(0xFF8C8C8C),
                    letterSpacing: 2.2,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          const Text(
            '00  APPEARANCE',
            style: TextStyle(
              color: Color(0xFFD95D39),
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _AppearanceCard(
                  title: 'PIRATE COMPASS',
                  subtitle: 'Brass & parchment',
                  icon: Icons.explore_rounded,
                  selected: _appearanceMode == AppearanceMode.pirate,
                  onTap: () => _setAppearanceMode(AppearanceMode.pirate),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _AppearanceCard(
                  title: 'MODERN DARK',
                  subtitle: 'Find My arrow',
                  icon: Icons.navigation_rounded,
                  selected: _appearanceMode == AppearanceMode.modern,
                  onTap: () => _setAppearanceMode(AppearanceMode.modern),
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),
          const Text(
            '01  CITY SELECTION',
            style: TextStyle(
              color: Color(0xFFD95D39),
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _cityController,
            onChanged: _onCityQueryChanged,
            decoration: InputDecoration(
              hintText: 'Search city',
              prefixIcon: const Icon(Icons.search, color: Color(0xFF777777)),
              filled: true,
              fillColor: _modeSurface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          if (_cityMatches.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              constraints: const BoxConstraints(maxHeight: 180),
              decoration: BoxDecoration(
                color: const Color(0xFF161616),
                borderRadius: BorderRadius.circular(12),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _cityMatches.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: Color(0xFF252525)),
                itemBuilder: (_, index) => ListTile(
                  dense: true,
                  title: Text(
                    _cityMatches[index].name.toUpperCase(),
                    style: const TextStyle(fontSize: 12, letterSpacing: 1),
                  ),
                  onTap: () => _selectCity(_cityMatches[index]),
                ),
              ),
            ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quickCities.map((city) {
              final selected = _city?.name == city.name;
              return ChoiceChip(
                label: Text(city.name),
                selected: selected,
                selectedColor: const Color(0xFFD95D39),
                onSelected: (_) => _selectCity(city),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: _autoDetecting ? null : _autoDetectCity,
            icon: _autoDetecting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location),
            label: Text(_autoDetecting ? 'LOCATING...' : 'AUTO-DETECT MY CITY'),
          ),
          const SizedBox(height: 32),
          const Text(
            '02  SENSOR ACCESS',
            style: TextStyle(
              color: Color(0xFFD95D39),
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 58,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD95D39),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _grantAndEnter,
              icon: const Icon(Icons.radar),
              label: const Text(
                'GRANT LOCATION & COMPASS ACCESS',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.1,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompass() {
    final distance = _formatDistance(_distanceMeters);
    final bearing = _bearing;
    final relative = (_bearing - _heading);
    final normalizedRelative = (relative + 180) % 360 - 180;
    final session = _session;
    final resting = session?.isResting ?? false;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Row(
            children: [
              const Text(
                'PUBCAPTAIN',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2.2,
                  fontSize: 12,
                ),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'CITY: ${_city?.name.toUpperCase() ?? ''}',
                    style: const TextStyle(
                      fontSize: 9,
                      color: Color(0xFF9A9A9A),
                      letterSpacing: 1.2,
                    ),
                  ),
                  Text(
                    'GPS ±${_position?.accuracy.round() ?? 0}m',
                    style: const TextStyle(
                      fontSize: 9,
                      color: Color(0xFF777777),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Appearance',
                onPressed: _showAppearanceMenu,
                icon: const Icon(Icons.palette_outlined, size: 18),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Color(0xFF232323)),
        if (session != null) _buildGuidanceStatusBar(session),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                const SizedBox(height: 16),
                if (_arrived || resting)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2ECC71).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: const Color(0xFF2ECC71)),
                    ),
                    child: Text(
                      resting
                          ? 'TELJESÍTVE · PIHENŐ'
                          : session != null
                          ? 'MEGÉRKEZTÉL'
                          : 'ARRIVED AT DESTINATION',
                      style: const TextStyle(
                        color: Color(0xFF2ECC71),
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.4,
                        fontSize: 10,
                      ),
                    ),
                  ),
                SizedBox(
                  height: 300,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        size: const Size(300, 300),
                        painter: _appearanceMode == AppearanceMode.modern
                            ? ModernArrowPainter(
                                relativeDegrees: normalizedRelative,
                                arrived: _arrived,
                              )
                            : CompassPainter(
                                relativeDegrees: normalizedRelative,
                                arrived: _arrived,
                              ),
                      ),
                    ],
                  ),
                ),
                Text(
                  distance,
                  style: const TextStyle(
                    fontSize: 44,
                    height: 1,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.5,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  constraints: const BoxConstraints(maxWidth: 340),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A1A1A),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(
                    '${session != null ? 'CÉL' : 'TARGET'}: ${_target?.name.toUpperCase() ?? 'NO TARGET'}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      fontSize: 11,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _TelemetryCard(
                        label: 'HEADING',
                        value: '${_heading.round()}°',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _TelemetryCard(
                        label: 'BEARING',
                        value: '${bearing.round()}°',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(() => _metric = !_metric),
                        borderRadius: BorderRadius.circular(12),
                        child: _TelemetryCard(
                          label: 'UNIT',
                          value: _metric ? 'M' : 'FT',
                          accent: true,
                        ),
                      ),
                    ),
                  ],
                ),
                if (kIsWeb) ...[
                  const SizedBox(height: 18),
                  const Text(
                    'DESKTOP HEADING TEST',
                    style: TextStyle(
                      fontSize: 9,
                      color: Color(0xFF777777),
                      letterSpacing: 1.5,
                    ),
                  ),
                  Slider(
                    value: _heading,
                    min: 0,
                    max: 360,
                    divisions: 360,
                    activeColor: const Color(0xFFD95D39),
                    onChanged: (value) => _updateHeading(value),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (session != null)
          _buildGuidanceControls(session)
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _openPubTour(),
                    icon: const Icon(Icons.route, size: 17),
                    label: const Text(
                      'KOCSMATÚRA',
                      style: TextStyle(
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w900,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _openPubSheet,
                    icon: const Icon(Icons.swap_horiz, size: 18),
                    label: const Text(
                      'PUB / VÁROSVÁLTÁS',
                      style: TextStyle(
                        letterSpacing: 0.5,
                        fontWeight: FontWeight.w900,
                        fontSize: 9,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // Iránytűs túravezetés
  // ---------------------------------------------------------------------

  void _ensureCityForGuidance(String name, double latitude, double longitude) {
    if (_city != null) return;
    _city = PubCity(
      name: name.isEmpty ? 'Túra' : name,
      latitude: latitude,
      longitude: longitude,
    );
    _cityController.text = _city!.name;
  }

  /// A compass célpontját az aktuális megállóra állítja.
  void _applyGuidanceTarget() {
    final stop = _session?.currentStop;
    setState(() {
      _target = stop?.toVenue();
      _arrived = false;
      _hasNotifiedArrival = false;
      _arrivalPromptKey = null;
    });
    _updateArrival();
  }

  void _persistSession() {
    final session = _session;
    if (session == null) return;
    if (session.isFinished) {
      _guidanceStorage.clear();
    } else {
      _guidanceStorage.save(session);
    }
  }

  Future<bool> _confirmDialog({
    required String title,
    required String message,
    required String confirmLabel,
    String cancelLabel = 'Mégsem',
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  /// Túra indítása a túraképernyőről. Igazat ad, ha elindult a vezetés.
  Future<bool> _startGuidance(PubTour tour) async {
    if (tour.stops.isEmpty) return false;
    final current = _session;
    if (current != null && !current.isFinished) {
      final replace = await _confirmDialog(
        title: 'Új túra indítása?',
        message:
            'Folyamatban van egy túra: ${current.tourName}. '
            'Az új túra indítása elveti a haladást.',
        confirmLabel: 'Új túra',
      );
      if (!replace || !mounted) return false;
    }
    final session = TourGuidanceSession.fromTour(tour);
    setState(() {
      _session = session;
      _ensureCityForGuidance(
        tour.startLocation.name,
        tour.startLocation.latitude,
        tour.startLocation.longitude,
      );
    });
    _applyGuidanceTarget();
    await _guidanceStorage.save(session);
    return true;
  }

  /// Induláskor felajánlja a félbehagyott túra folytatását.
  Future<void> _offerResumeGuidance() async {
    final saved = await _guidanceStorage.load();
    if (saved == null || !mounted || _session != null) return;
    final resume = await _confirmDialog(
      title: 'Folytatod a túrát?',
      message:
          '${saved.tourName}\n'
          '${saved.completedCount}/${saved.stops.length} állomás teljesítve.',
      confirmLabel: 'Folytatás',
      cancelLabel: 'Elvetés',
    );
    if (!mounted) return;
    if (!resume) {
      await _guidanceStorage.clear();
      return;
    }
    final reference = saved.currentStop ?? saved.stops.first;
    setState(() {
      _session = saved;
      _ensureCityForGuidance('Túra', reference.latitude, reference.longitude);
    });
    _applyGuidanceTarget();
  }

  /// Megerősítő kérdés, ha a felhasználó a megálló közelébe ért.
  Future<void> _promptArrival() async {
    final session = _session;
    if (session == null || !session.isNavigating || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final stop = session.currentStop;
    if (stop == null) return;
    final key = '${session.tourId}:${session.currentIndex}';
    if (_arrivalPromptKey == key) return;
    _arrivalPromptKey = key;
    final confirmed = await _confirmDialog(
      title: 'Megérkeztetek?',
      message: 'Megérkeztetek ide: ${stop.name}?',
      confirmLabel: 'Igen, megérkeztünk',
      cancelLabel: 'Még nem',
    );
    if (confirmed && mounted) _confirmArrival();
  }

  void _confirmArrival() {
    final session = _session;
    if (session == null || !session.confirmArrival()) return;
    _persistSession();
    if (session.isFinished) {
      setState(() {
        _target = null;
        _arrived = false;
      });
    } else {
      setState(() {});
      _askNextStop();
    }
  }

  Future<void> _askNextStop() async {
    final session = _session;
    final done = session?.currentStop;
    final next = session?.nextStop;
    if (session == null || done == null || next == null) return;
    final go = await _confirmDialog(
      title: 'Teljesítve: ${done.name}',
      message: 'Mehetünk a következő állomásra: ${next.name}?',
      confirmLabel: 'Mehetünk',
      cancelLabel: 'Még pihenünk',
    );
    if (go && mounted) _proceedToNext();
  }

  void _proceedToNext() {
    final session = _session;
    if (session == null || !session.proceedToNext()) return;
    _persistSession();
    _applyGuidanceTarget();
  }

  Future<void> _skipCurrentStop() async {
    final session = _session;
    final stop = session?.currentStop;
    if (session == null || stop == null || !session.isNavigating) return;
    final skip = await _confirmDialog(
      title: 'Állomás kihagyása',
      message: 'Kihagyod ezt az állomást: ${stop.name}?',
      confirmLabel: 'Kihagyom',
    );
    if (!skip || !mounted || !session.skipCurrent()) return;
    _persistSession();
    if (session.isFinished) {
      setState(() {
        _target = null;
        _arrived = false;
      });
    } else {
      _applyGuidanceTarget();
    }
  }

  void _goBackStop() {
    final session = _session;
    if (session == null || !session.goBack()) return;
    _persistSession();
    _applyGuidanceTarget();
  }

  Future<void> _cancelGuidance() async {
    final session = _session;
    if (session == null) return;
    final cancel = await _confirmDialog(
      title: 'Túra megszakítása',
      message: 'Megszakítod a túrát: ${session.tourName}? A haladás elvész.',
      confirmLabel: 'Megszakítom',
      cancelLabel: 'Folytatom',
    );
    if (cancel && mounted) await _endGuidance();
  }

  Future<void> _endGuidance() async {
    setState(() {
      _session = null;
      _target = null;
      _arrived = false;
      _hasNotifiedArrival = false;
      _arrivalPromptKey = null;
    });
    await _guidanceStorage.clear();
  }

  /// Áttekintő térkép az aktuális túrához (csak olvasható nézet).
  Future<void> _openGuidanceMap() async {
    final session = _session;
    if (session == null) return;
    final reference = session.currentStop ?? session.stops.last;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PubTourScreen(
          initialStart: TourPoint(
            name: reference.name,
            latitude: reference.latitude,
            longitude: reference.longitude,
          ),
          sharedTourId: session.tourId,
        ),
      ),
    );
    if (mounted) _updateArrival();
  }

  String _formatElapsed(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;
    return hours > 0 ? '$hours ó $minutes p' : '$minutes p';
  }

  String _formatClock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  Widget _buildGuidanceStatusBar(TourGuidanceSession session) {
    final total = session.stops.length;
    final handled = session.completedCount + session.skippedCount;
    final stop = session.currentStop;
    final station = StringBuffer(
      '${session.currentIndex + 1}. ÁLLOMÁS / $total',
    );
    if (session.isResting) station.write(' · PIHENŐ');
    if (stop != null) station.write(' · ${stop.name.toUpperCase()}');
    return Container(
      color: _modeSurface,
      padding: const EdgeInsets.fromLTRB(18, 8, 6, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.route, size: 16, color: Color(0xFFD95D39)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.tourName.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      station.toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF9A9A9A),
                        letterSpacing: 1,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Túra megszakítása',
                onPressed: _cancelGuidance,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: handled / total,
                minHeight: 4,
                color: const Color(0xFFD95D39),
                backgroundColor: const Color(0xFF2A2A2A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _guidanceButton(String label, IconData icon, VoidCallback? onPressed) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      icon: Icon(icon, size: 16),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          letterSpacing: 0.6,
          fontWeight: FontWeight.w900,
          fontSize: 10,
        ),
      ),
    );
  }

  Widget _buildGuidanceControls(TourGuidanceSession session) {
    final next = session.nextStop;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (session.isResting && next != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'KÖVETKEZŐ: ${next.name.toUpperCase()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF9A9A9A),
                  letterSpacing: 1.2,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD95D39),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: session.isResting ? _proceedToNext : _confirmArrival,
              icon: Icon(
                session.isResting
                    ? Icons.directions_walk
                    : Icons.check_circle_outline,
              ),
              label: Text(
                session.isResting ? 'INDULÁS A KÖVETKEZŐRE' : 'MEGÉRKEZTÜNK',
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.1,
                  fontSize: 12,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (session.isNavigating) ...[
                Expanded(
                  child: _guidanceButton(
                    'ELŐZŐ',
                    Icons.skip_previous,
                    session.canGoBack ? _goBackStop : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _guidanceButton(
                    'KIHAGYÁS',
                    Icons.skip_next,
                    _skipCurrentStop,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _guidanceButton(
                  'TÉRKÉP',
                  Icons.map_outlined,
                  _openGuidanceMap,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTourFinished(TourGuidanceSession session) {
    final total = session.stops.length;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(
            Icons.emoji_events_outlined,
            size: 64,
            color: Color(0xFFD95D39),
          ),
          const SizedBox(height: 16),
          const Text(
            'A TÚRA KÉSZ!',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w900,
              letterSpacing: 3,
              fontSize: 22,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            session.tourName,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF9A9A9A), fontSize: 13),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: _TelemetryCard(
                  label: 'TELJESÍTETT ÁLLOMÁS',
                  value: '${session.completedCount}/$total',
                  accent: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _TelemetryCard(
                  label: 'ÖSSZES IDŐ',
                  value: _formatElapsed(session.elapsed()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          for (final stop in session.stops)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                session.isCompleted(stop)
                    ? Icons.check_circle
                    : Icons.remove_circle_outline,
                color: session.isCompleted(stop)
                    ? const Color(0xFF2ECC71)
                    : const Color(0xFF777777),
              ),
              title: Text(
                stop.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                session.isCompleted(stop)
                    ? _formatClock(session.completedAt(stop)!)
                    : 'kihagyva',
                style: const TextStyle(color: Color(0xFF9A9A9A), fontSize: 12),
              ),
            ),
          const SizedBox(height: 24),
          SizedBox(
            height: 54,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD95D39),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _endGuidance,
              child: const Text(
                'VISSZA A FŐKÉPERNYŐRE',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _updateHeading(double heading) {
    if (!mounted) return;
    final normalized = (heading % 360 + 360) % 360;
    setState(() => _heading = normalized);

    if (_target == null) return;
    final relative = ((_bearing - normalized + 180) % 360) - 180;
    if (relative.abs() <= 3) {
      final now = DateTime.now();
      if (_lastAlignedHaptic == null ||
          now.difference(_lastAlignedHaptic!) > const Duration(seconds: 2)) {
        _lastAlignedHaptic = now;
        if (kIsWeb) {
          triggerBrowserHaptic();
        } else {
          HapticFeedback.lightImpact();
        }
      }
    }
  }
}

class _TelemetryCard extends StatelessWidget {
  const _TelemetryCard({
    required this.label,
    required this.value,
    this.accent = false,
  });
  final String label;
  final String value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 74,
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF777777),
              fontSize: 9,
              letterSpacing: 1.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            value,
            style: TextStyle(
              color: accent ? const Color(0xFFD95D39) : Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = selected ? const Color(0xFFD95D39) : const Color(0xFF343434);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 92,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF181818),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent, width: selected ? 1.5 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              color: selected
                  ? const Color(0xFFD95D39)
                  : const Color(0xFF777777),
              size: 22,
            ),
            const Spacer(),
            Text(
              title,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
                color: selected ? Colors.white : const Color(0xFFAAAAAA),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 8, color: Color(0xFF777777)),
            ),
          ],
        ),
      ),
    );
  }
}

class SeasonalSnowPainter extends CustomPainter {
  SeasonalSnowPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.72);

    for (int i = 0; i < 46; i++) {
      final seed = (i * 37.0 + 11.0) % 97.0;
      final depth = 0.55 + ((i * 19) % 45) / 100;
      final baseX = size.width * ((seed / 97) * 1.12 - 0.06);
      final drift = math.sin((progress * math.pi * 2) + i * 0.7) * 8 * depth;
      final y =
          ((progress * (size.height + 80) * depth) + i * 31) %
              (size.height + 80) -
          40;
      final radius = 1.2 + (i % 4) * 0.55;
      canvas.drawCircle(Offset(baseX + drift, y), radius * depth, paint);
    }
  }

  @override
  bool shouldRepaint(covariant SeasonalSnowPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

class ModernArrowPainter extends CustomPainter {
  ModernArrowPainter({required this.relativeDegrees, required this.arrived});
  final double relativeDegrees;
  final bool arrived;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.43;
    final accent = arrived ? const Color(0xFF2ECC71) : const Color(0xFF5D9EFF);

    canvas.drawCircle(center, radius, Paint()..color = const Color(0xFF151515));
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFF343434)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    for (final factor in [0.28, 0.58, 0.82]) {
      canvas.drawCircle(
        center,
        radius * factor,
        Paint()
          ..color = const Color(0xFF292929)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }

    for (int degree = 0; degree < 360; degree += 15) {
      final radians = degree * math.pi / 180;
      final major = degree % 90 == 0;
      final p1 = Offset(
        center.dx + math.sin(radians) * (radius - (major ? 18 : 10)),
        center.dy - math.cos(radians) * (radius - (major ? 18 : 10)),
      );
      final p2 = Offset(
        center.dx + math.sin(radians) * (radius - 4),
        center.dy - math.cos(radians) * (radius - 4),
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = major ? const Color(0xFF777777) : const Color(0xFF404040)
          ..strokeWidth = major ? 1.8 : 1,
      );
    }

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(relativeDegrees * math.pi / 180);

    final arrow = Path()
      ..moveTo(0, -radius * 0.74)
      ..lineTo(-27, 52)
      ..quadraticBezierTo(0, 38, 27, 52)
      ..close();
    canvas.drawShadow(arrow, accent, 14, true);
    canvas.drawPath(arrow, Paint()..color = accent);

    final whiteCore = Path()
      ..moveTo(0, -radius * 0.68)
      ..lineTo(-8, 20)
      ..lineTo(0, 10)
      ..lineTo(8, 20)
      ..close();
    canvas.drawPath(whiteCore, Paint()..color = Colors.white);

    canvas.restore();
    canvas.drawCircle(center, 7, Paint()..color = Colors.white);
    canvas.drawCircle(center, 3, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(covariant ModernArrowPainter oldDelegate) =>
      oldDelegate.relativeDegrees != relativeDegrees ||
      oldDelegate.arrived != arrived;
}

class CompassPainter extends CustomPainter {
  CompassPainter({required this.relativeDegrees, required this.arrived});
  final double relativeDegrees;
  final bool arrived;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.43;
    const brass = Color(0xFFC8A44D);
    const darkBrass = Color(0xFF7A5A26);
    const parchment = Color(0xFF24201A);
    final accent = arrived ? const Color(0xFF2ECC71) : const Color(0xFFD95D39);

    canvas.drawCircle(
      center,
      radius + 12,
      Paint()..color = const Color(0xFF090909),
    );
    canvas.drawCircle(
      center,
      radius + 10,
      Paint()
        ..color = const Color(0xFF17130E)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      radius + 8,
      Paint()
        ..color = darkBrass
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawCircle(
      center,
      radius + 3,
      Paint()
        ..color = brass
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawCircle(
      center,
      radius - 2,
      Paint()
        ..color = parchment
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      radius - 5,
      Paint()
        ..color = const Color(0xFFAA8A44)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    for (int degree = 0; degree < 360; degree += 5) {
      final radians = degree * math.pi / 180;
      final major = degree % 30 == 0;
      final cardinal = degree % 90 == 0;
      final inner =
          radius -
          (cardinal
              ? 20
              : major
              ? 14
              : 8);
      final outer = radius - 3;
      final p1 = Offset(
        center.dx + math.sin(radians) * inner,
        center.dy - math.cos(radians) * inner,
      );
      final p2 = Offset(
        center.dx + math.sin(radians) * outer,
        center.dy - math.cos(radians) * outer,
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = cardinal ? brass : const Color(0xFF6F654C)
          ..strokeWidth = cardinal
              ? 2.2
              : major
              ? 1.4
              : 0.7,
      );
    }

    void drawCardinal(String label, double degree, double distance) {
      final radians = degree * math.pi / 180;
      final position = Offset(
        center.dx + math.sin(radians) * distance,
        center.dy - math.cos(radians) * distance,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: brass,
            fontSize: 21,
            fontFamily: 'serif',
            fontWeight: FontWeight.w900,
            letterSpacing: 2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, position - Offset(tp.width / 2, tp.height / 2));
    }

    drawCardinal('N', 0, radius - 40);
    drawCardinal('E', 90, radius - 40);
    drawCardinal('S', 180, radius - 40);
    drawCardinal('W', 270, radius - 40);

    for (int degree = 0; degree < 360; degree += 45) {
      final radians = degree * math.pi / 180;
      final outer = radius - 35;
      final inner = radius - 78;
      final p1 = Offset(
        center.dx + math.sin(radians) * inner,
        center.dy - math.cos(radians) * inner,
      );
      final p2 = Offset(
        center.dx + math.sin(radians) * outer,
        center.dy - math.cos(radians) * outer,
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = const Color(0xFF8E7845)
          ..strokeWidth = 1.2,
      );
    }

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(relativeDegrees * math.pi / 180);

    final north = Path()
      ..moveTo(0, -radius * 0.68)
      ..lineTo(-9, -18)
      ..lineTo(0, 5)
      ..lineTo(9, -18)
      ..close();
    canvas.drawShadow(north, Colors.black, 4, true);
    canvas.drawPath(north, Paint()..color = accent);

    final south = Path()
      ..moveTo(0, radius * 0.68)
      ..lineTo(-7, 18)
      ..lineTo(0, -5)
      ..lineTo(7, 18)
      ..close();
    canvas.drawPath(south, Paint()..color = const Color(0xFFD0C49A));

    canvas.restore();

    canvas.drawCircle(center, 13, Paint()..color = darkBrass);
    canvas.drawCircle(center, 9, Paint()..color = brass);
    canvas.drawCircle(center, 4, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(covariant CompassPainter oldDelegate) =>
      oldDelegate.relativeDegrees != relativeDegrees ||
      oldDelegate.arrived != arrived;
}

class _VenueSheet extends StatefulWidget {
  const _VenueSheet({
    required this.city,
    required this.venues,
    required this.position,
    required this.loading,
    required this.error,
    required this.onRefresh,
    required this.onChangeCity,
    required this.onSelect,
    required this.surfaceColor,
  });
  final PubCity city;
  final List<PubVenue> venues;
  final Position? position;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;
  final VoidCallback onChangeCity;
  final ValueChanged<PubVenue> onSelect;
  final Color surfaceColor;

  @override
  State<_VenueSheet> createState() => _VenueSheetState();
}

class _VenueSheetState extends State<_VenueSheet> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.venues
        .where(
          (venue) => venue.name.toLowerCase().contains(_filter.toLowerCase()),
        )
        .toList();
    return Container(
      height: MediaQuery.sizeOf(context).height * 0.72,
      decoration: BoxDecoration(
        color: widget.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 9),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFF555555),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'ACTIVE CITY: ${widget.city.name.toUpperCase()}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.4,
                      fontSize: 12,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: widget.onChangeCity,
                  child: const Text('CHANGE CITY'),
                ),
                IconButton(
                  onPressed: () async {
                    await widget.onRefresh();
                    if (mounted) setState(() {});
                  },
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              onChanged: (value) => setState(() => _filter = value),
              decoration: InputDecoration(
                hintText: 'Filter pubs and bars',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: const Color(0xFF1A1A1A),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: widget.loading
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFFD95D39)),
                  )
                : filtered.isEmpty
                ? Center(
                    child: Text(
                      widget.error ?? 'NO VENUES FOUND',
                      style: const TextStyle(
                        letterSpacing: 1.5,
                        color: Color(0xFF777777),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, index) {
                      final venue = filtered[index];
                      final meters = widget.position == null
                          ? 0
                          : Geolocator.distanceBetween(
                              widget.position!.latitude,
                              widget.position!.longitude,
                              venue.latitude,
                              venue.longitude,
                            );
                      final distance = meters >= 1000
                          ? '${(meters / 1000).toStringAsFixed(1)} km'
                          : '${meters.round()} m';
                      return ListTile(
                        tileColor: widget.surfaceColor,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        title: Text(
                          venue.name.toUpperCase(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            fontSize: 13,
                          ),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            venue.category,
                            style: const TextStyle(
                              color: Color(0xFFD95D39),
                              fontSize: 9,
                              letterSpacing: 1.8,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        trailing: Text(
                          distance,
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                        onTap: () => widget.onSelect(venue),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

enum AppearanceMode { pirate, modern }
