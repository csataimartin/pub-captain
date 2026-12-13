import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pub_captain/tour_guidance.dart';
import 'package:pub_captain/tour_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<GuidanceStop> _stops(int count) => List.generate(
  count,
  (i) => GuidanceStop(
    id: 'stop$i',
    name: 'Kocsma $i',
    category: 'PUB',
    latitude: 46.25 + i * 0.001,
    longitude: 20.14,
  ),
);

TourGuidanceSession _session(int count, DateTime start) =>
    TourGuidanceSession.start(
      tourId: 'tour1',
      tourName: 'Szegedi este',
      stops: _stops(count),
      now: start,
    );

void main() {
  final start = DateTime(2026, 12, 13, 20);

  group('TourGuidanceSession', () {
    test('indulás az első megállónál, navigáló fázisban', () {
      final session = _session(3, start);
      expect(session.currentStop?.id, 'stop0');
      expect(session.phase, GuidancePhase.navigating);
      expect(session.canGoBack, isFalse);
      expect(session.nextStop?.id, 'stop1');
    });

    test('üres megállólistával nem indítható', () {
      expect(
        () => TourGuidanceSession.start(
          tourId: 't',
          tourName: 'T',
          stops: const [],
        ),
        throwsArgumentError,
      );
    });

    test('megérkezés megerősítése pihenőt indít, majd tovább lehet lépni', () {
      final session = _session(3, start);
      expect(session.confirmArrival(start), isTrue);
      expect(session.phase, GuidancePhase.resting);
      expect(session.completedCount, 1);
      expect(session.isCompleted(session.stops[0]), isTrue);

      expect(session.proceedToNext(), isTrue);
      expect(session.currentStop?.id, 'stop1');
      expect(session.phase, GuidancePhase.navigating);
    });

    test('pihenés közben a megérkezés és a kihagyás nem engedett', () {
      final session = _session(3, start)..confirmArrival(start);
      expect(session.confirmArrival(), isFalse);
      expect(session.skipCurrent(), isFalse);
      expect(session.goBack(), isFalse);
    });

    test('navigálás közben nem lehet továbblépni pihenő nélkül', () {
      final session = _session(3, start);
      expect(session.proceedToNext(), isFalse);
      expect(session.currentIndex, 0);
    });

    test('kihagyás továbblép, és kihagyottnak jelöli az állomást', () {
      final session = _session(3, start);
      expect(session.skipCurrent(), isTrue);
      expect(session.currentStop?.id, 'stop1');
      expect(session.isSkipped(session.stops[0]), isTrue);
      expect(session.skippedCount, 1);
      expect(session.phase, GuidancePhase.navigating);
    });

    test('vissza az előzőre törli az előző jelölését', () {
      final session = _session(3, start)
        ..confirmArrival(start)
        ..proceedToNext();
      expect(session.canGoBack, isTrue);
      expect(session.goBack(), isTrue);
      expect(session.currentStop?.id, 'stop0');
      expect(session.completedCount, 0);
      expect(session.phase, GuidancePhase.navigating);
    });

    test('az utolsó megálló megerősítése befejezi a túrát', () {
      final session = _session(2, start)
        ..confirmArrival(start)
        ..proceedToNext();
      expect(session.isLastStop, isTrue);
      expect(session.nextStop, isNull);

      final end = start.add(const Duration(minutes: 95));
      session.confirmArrival(end);
      expect(session.isFinished, isTrue);
      expect(session.currentStop, isNull);
      expect(session.completedCount, 2);
      expect(session.elapsed(), const Duration(minutes: 95));
      expect(session.proceedToNext(), isFalse);
    });

    test('az utolsó megálló kihagyása is befejezi a túrát', () {
      final session = _session(1, start);
      expect(session.skipCurrent(start), isTrue);
      expect(session.isFinished, isTrue);
      expect(session.completedCount, 0);
      expect(session.skippedCount, 1);
    });

    test('JSON oda-vissza megőrzi az állapotot', () {
      final session = _session(4, start)
        ..confirmArrival(start.add(const Duration(minutes: 5)))
        ..proceedToNext()
        ..skipCurrent();
      final restored = TourGuidanceSession.fromJson(
        jsonDecode(jsonEncode(session.toJson())) as Map<String, dynamic>,
      );
      expect(restored.tourId, 'tour1');
      expect(restored.currentIndex, 2);
      expect(restored.phase, GuidancePhase.navigating);
      expect(restored.completedCount, 1);
      expect(restored.skippedCount, 1);
      expect(restored.startedAt, start);
      expect(restored.stops.length, 4);
    });

    test('sérült JSON FormatException-t dob', () {
      final json = _session(2, start).toJson()..['currentIndex'] = 9;
      expect(() => TourGuidanceSession.fromJson(json), throwsFormatException);
    });

    test('PubTour-ból a megállók sorrendben átkerülnek', () {
      final tour = PubTour(
        id: 'abc',
        name: 'Túra',
        mode: 'auto',
        startLocation: const TourPoint(latitude: 46.25, longitude: 20.14),
        startTime: start,
        stops: const [
          TourStop(
            id: 'a',
            name: 'A kocsma',
            category: 'PUB',
            latitude: 46.251,
            longitude: 20.141,
          ),
          TourStop(
            id: 'b',
            name: 'B kocsma',
            category: 'BAR',
            latitude: 46.252,
            longitude: 20.142,
          ),
        ],
        route: const TourRoute(
          coordinates: [],
          legs: [],
          totalDistance: 0,
          totalDuration: 0,
          provider: 'estimate',
        ),
        radius: 5000,
        maxWalkingDistance: 8000,
        updatedAt: start,
      );
      final session = TourGuidanceSession.fromTour(tour, now: start);
      expect(session.tourId, 'abc');
      expect(session.stops.map((s) => s.id), ['a', 'b']);
      expect(session.currentStop?.toVenue().category, 'PUB');
    });
  });

  group('TourGuidanceStorage', () {
    const storage = TourGuidanceStorage();

    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('mentett, félbehagyott túra visszatölthető', () async {
      final session = _session(3, start)..confirmArrival(start);
      await storage.save(session);
      final loaded = await storage.load();
      expect(loaded, isNotNull);
      expect(loaded!.phase, GuidancePhase.resting);
      expect(loaded.completedCount, 1);
    });

    test('befejezett túrát nem tölt vissza', () async {
      final session = _session(1, start)..confirmArrival(start);
      await storage.save(session);
      expect(await storage.load(), isNull);
    });

    test('törlés után nincs mentett túra', () async {
      await storage.save(_session(2, start));
      await storage.clear();
      expect(await storage.load(), isNull);
    });

    test('sérült mentés null-t ad és törlődik', () async {
      SharedPreferences.setMockInitialValues({
        TourGuidanceStorage.storageKey: '{rossz json',
      });
      expect(await storage.load(), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(TourGuidanceStorage.storageKey), isFalse);
    });
  });

  test('a megérkezési küszöb határán belül megérkezettnek számít', () {
    expect(isWithinArrivalRange(kArrivalThresholdMeters), isTrue);
    expect(isWithinArrivalRange(kArrivalThresholdMeters + 0.1), isFalse);
  });
}
