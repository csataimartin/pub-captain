import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'tour_models.dart';

/// Távolság (méter), amin belül a felhasználó megérkezettnek számít egy
/// kocsmánál. A compass képernyő egycélpontos és túra módja is ezt használja.
const double kArrivalThresholdMeters = 15;

bool isWithinArrivalRange(double distanceMeters) =>
    distanceMeters <= kArrivalThresholdMeters;

/// A túravezetés fázisai.
///
/// * [navigating]: az iránytű az aktuális megállóhoz vezet.
/// * [resting]: az aktuális megállót teljesítették, pihenő van; a következő
///   megállóra a felhasználó indítja el az iránytűt.
/// * [finished]: minden megálló teljesítve vagy kihagyva.
enum GuidancePhase { navigating, resting, finished }

/// A túra egy megállója, a túravezetés számára szükséges adatokkal.
class GuidanceStop {
  const GuidanceStop({
    required this.id,
    required this.name,
    required this.category,
    required this.latitude,
    required this.longitude,
  });

  final String id;
  final String name;
  final String category;
  final double latitude;
  final double longitude;

  factory GuidanceStop.fromTourStop(TourStop stop) => GuidanceStop(
    id: stop.id,
    name: stop.name,
    category: stop.category,
    latitude: stop.latitude,
    longitude: stop.longitude,
  );

  factory GuidanceStop.fromJson(Map<String, dynamic> json) => GuidanceStop(
    id: json['id'] as String,
    name: json['name'] as String,
    category: (json['category'] as String?) ?? 'PUB',
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'latitude': latitude,
    'longitude': longitude,
  };

  /// A meglévő compass logika [PubVenue] célpontot vár.
  PubVenue toVenue() => PubVenue(
    id: id,
    name: name,
    category: category,
    latitude: latitude,
    longitude: longitude,
  );
}

/// Egy folyamatban lévő iránytűs túravezetés állapota. UI-tól független,
/// ezért egyszerűen tesztelhető.
class TourGuidanceSession {
  TourGuidanceSession({
    required this.tourId,
    required this.tourName,
    required List<GuidanceStop> stops,
    required this.startedAt,
    int currentIndex = 0,
    GuidancePhase phase = GuidancePhase.navigating,
    Map<String, DateTime>? completed,
    Set<String>? skipped,
    DateTime? finishedAt,
  }) : stops = List.unmodifiable(stops),
       _currentIndex = currentIndex,
       _phase = phase,
       _completed = {...?completed},
       _skipped = {...?skipped},
       _finishedAt = finishedAt;

  /// Új vezetés indítása az első megállótól.
  factory TourGuidanceSession.start({
    required String tourId,
    required String tourName,
    required List<GuidanceStop> stops,
    DateTime? now,
  }) {
    if (stops.isEmpty) {
      throw ArgumentError('A túrához legalább egy megálló szükséges.');
    }
    return TourGuidanceSession(
      tourId: tourId,
      tourName: tourName,
      stops: stops,
      startedAt: now ?? DateTime.now(),
    );
  }

  factory TourGuidanceSession.fromTour(PubTour tour, {DateTime? now}) =>
      TourGuidanceSession.start(
        tourId: tour.id,
        tourName: tour.name,
        stops: tour.stops.map(GuidanceStop.fromTourStop).toList(),
        now: now,
      );

  factory TourGuidanceSession.fromJson(Map<String, dynamic> json) {
    final stops = (json['stops'] as List<dynamic>)
        .map((stop) => GuidanceStop.fromJson(stop as Map<String, dynamic>))
        .toList();
    if (stops.isEmpty) {
      throw const FormatException('A mentett túravezetésben nincs megálló.');
    }
    final index = (json['currentIndex'] as num).toInt();
    if (index < 0 || index >= stops.length) {
      throw const FormatException('Érvénytelen megálló-index.');
    }
    final phaseName = json['phase'] as String;
    final phase = GuidancePhase.values.firstWhere(
      (value) => value.name == phaseName,
      orElse: () => throw const FormatException('Ismeretlen fázis.'),
    );
    final completed = (json['completed'] as Map<String, dynamic>? ?? const {})
        .map((key, value) => MapEntry(key, DateTime.parse(value as String)));
    final skipped = (json['skipped'] as List<dynamic>? ?? const [])
        .map((value) => value as String)
        .toSet();
    final finishedAt = json['finishedAt'];
    return TourGuidanceSession(
      tourId: json['tourId'] as String,
      tourName: json['tourName'] as String,
      stops: stops,
      startedAt: DateTime.parse(json['startedAt'] as String),
      currentIndex: index,
      phase: phase,
      completed: completed,
      skipped: skipped,
      finishedAt: finishedAt is String ? DateTime.parse(finishedAt) : null,
    );
  }

  final String tourId;
  final String tourName;
  final List<GuidanceStop> stops;
  final DateTime startedAt;

  int _currentIndex;
  GuidancePhase _phase;
  final Map<String, DateTime> _completed;
  final Set<String> _skipped;
  DateTime? _finishedAt;

  int get currentIndex => _currentIndex;
  GuidancePhase get phase => _phase;
  bool get isFinished => _phase == GuidancePhase.finished;
  bool get isNavigating => _phase == GuidancePhase.navigating;
  bool get isResting => _phase == GuidancePhase.resting;
  DateTime? get finishedAt => _finishedAt;

  /// Az aktuális megálló; befejezett túránál null.
  GuidanceStop? get currentStop => isFinished ? null : stops[_currentIndex];

  /// A következő megálló; az utolsónál és befejezett túránál null.
  GuidanceStop? get nextStop => !isFinished && _currentIndex + 1 < stops.length
      ? stops[_currentIndex + 1]
      : null;

  bool get isLastStop => _currentIndex == stops.length - 1;
  bool get canGoBack => isNavigating && _currentIndex > 0;

  int get completedCount => _completed.length;
  int get skippedCount => _skipped.length;
  bool isCompleted(GuidanceStop stop) => _completed.containsKey(stop.id);
  bool isSkipped(GuidanceStop stop) => _skipped.contains(stop.id);
  DateTime? completedAt(GuidanceStop stop) => _completed[stop.id];

  Duration elapsed([DateTime? now]) =>
      (_finishedAt ?? now ?? DateTime.now()).difference(startedAt);

  /// A felhasználó megerősítette, hogy megérkeztek az aktuális megállóhoz.
  /// Az utolsó megállónál a túra befejeződik, egyébként pihenő következik.
  bool confirmArrival([DateTime? now]) {
    if (!isNavigating) return false;
    final time = now ?? DateTime.now();
    final stop = stops[_currentIndex];
    _skipped.remove(stop.id);
    _completed[stop.id] = time;
    if (isLastStop) {
      _finish(time);
    } else {
      _phase = GuidancePhase.resting;
    }
    return true;
  }

  /// Pihenőből indulás a következő megállóra.
  bool proceedToNext() {
    if (!isResting) return false;
    _currentIndex++;
    _phase = GuidancePhase.navigating;
    return true;
  }

  /// Az aktuális megálló kihagyása (pl. zárva van a kocsma).
  bool skipCurrent([DateTime? now]) {
    if (!isNavigating) return false;
    final stop = stops[_currentIndex];
    _completed.remove(stop.id);
    _skipped.add(stop.id);
    if (isLastStop) {
      _finish(now ?? DateTime.now());
    } else {
      _currentIndex++;
    }
    return true;
  }

  /// Vissza az előző megállóra; az előző megálló jelölése törlődik.
  bool goBack() {
    if (!canGoBack) return false;
    _currentIndex--;
    final stop = stops[_currentIndex];
    _completed.remove(stop.id);
    _skipped.remove(stop.id);
    return true;
  }

  void _finish(DateTime time) {
    _phase = GuidancePhase.finished;
    _finishedAt = time;
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'tourId': tourId,
    'tourName': tourName,
    'startedAt': startedAt.toIso8601String(),
    'currentIndex': _currentIndex,
    'phase': _phase.name,
    'finishedAt': _finishedAt?.toIso8601String(),
    'stops': stops.map((stop) => stop.toJson()).toList(),
    'completed': _completed.map(
      (key, value) => MapEntry(key, value.toIso8601String()),
    ),
    'skipped': _skipped.toList(),
  };
}

/// A félbehagyott túravezetés mentése kliensoldalon (nincs backend).
class TourGuidanceStorage {
  const TourGuidanceStorage();

  static const storageKey = 'tour_guidance_session_v1';

  /// A mentett, még nem befejezett vezetés, vagy null. Sérült vagy befejezett
  /// mentést eldob.
  Future<TourGuidanceSession?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null) return null;
      final session = TourGuidanceSession.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      if (session.isFinished) {
        await prefs.remove(storageKey);
        return null;
      }
      return session;
    } catch (_) {
      await clear();
      return null;
    }
  }

  Future<void> save(TourGuidanceSession session) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, jsonEncode(session.toJson()));
    } catch (_) {
      // A mentés nem kritikus: a vezetés memóriában tovább működik.
    }
  }

  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(storageKey);
    } catch (_) {
      // Nincs mit tenni, ha a tárolás nem elérhető.
    }
  }
}
