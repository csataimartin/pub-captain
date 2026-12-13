import 'package:flutter_test/flutter_test.dart';
import 'package:pub_captain/tour_models.dart';

void main() {
  test('parses route geometry, walking legs, and estimated stop arrivals', () {
    final tour = PubTour.fromJson({
      'id': '0123456789abcdef0123456789abcdef',
      'name': 'Szeged evening',
      'mode': 'manual',
      'startLocation': {
        'name': 'Dugonics tér',
        'latitude': 46.253,
        'longitude': 20.141,
      },
      'startTime': '2026-12-13T19:00:00+00:00',
      'radius': 5000,
      'maxWalkingDistance': 8000,
      'updatedAt': '2026-12-13T18:00:00+00:00',
      'stops': [
        {
          'id': '123',
          'name': 'Example Pub',
          'category': 'PUB',
          'latitude': 46.254,
          'longitude': 20.142,
          'estimatedArrival': '2026-12-13T19:08:00+00:00',
        },
      ],
      'route': {
        'coordinates': [
          [20.141, 46.253],
          [20.142, 46.254],
        ],
        'legs': [
          {'distance': 620, 'duration': 480},
        ],
        'totalDistance': 620,
        'totalDuration': 480,
        'provider': 'openrouteservice',
      },
    });

    expect(tour.stops.single.name, 'Example Pub');
    expect(tour.stops.single.estimatedArrival, isNotNull);
    expect(tour.route.coordinates.first.latitude, 46.253);
    expect(tour.route.coordinates.first.longitude, 20.141);
    expect(tour.route.legs.single.distance, 620);
  });
}
