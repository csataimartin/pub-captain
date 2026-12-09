import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'venue_repository.dart';

class OsmOverpassVenueRepository implements VenueRepository {
  OsmOverpassVenueRepository({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;
  static const _userAgent = 'PubCaptain/1.0';

  Map<String, String> get _headers => const {
    'User-Agent': _userAgent,
    'Accept': 'application/json',
  };

  @override
  Future<List<PubCity>> searchCities(String query) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': query,
      'format': 'json',
      'addressdetails': '1',
      'limit': '8',
      'featuretype': 'city',
    });
    final response = await _client.get(uri, headers: _headers);
    if (response.statusCode != 200) return const [];
    final rows = jsonDecode(response.body) as List<dynamic>;
    return rows
        .map((row) => PubCity.fromNominatim(row as Map<String, dynamic>))
        .where((city) => city.latitude != 0 && city.longitude != 0)
        .toList();
  }

  @override
  Future<PubCity?> reverseCity(double latitude, double longitude) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'lat': latitude.toString(),
      'lon': longitude.toString(),
      'format': 'json',
      'zoom': '10',
      'addressdetails': '1',
    });
    final response = await _client.get(uri, headers: _headers);
    if (response.statusCode != 200) return null;
    final row = jsonDecode(response.body) as Map<String, dynamic>;
    final address = row['address'] as Map<String, dynamic>?;
    final name =
        address?['city'] ??
        address?['town'] ??
        address?['village'] ??
        address?['municipality'];
    if (name is! String) return null;
    return PubCity(name: name, latitude: latitude, longitude: longitude);
  }

  @override
  Future<List<PubVenue>> fetchNearbyVenues(PubCity city) async {
    final query =
        '[out:json][timeout:15];(nwr["amenity"="pub"](around:5000,${city.latitude},${city.longitude});nwr["amenity"="bar"](around:5000,${city.latitude},${city.longitude}););out center tags;';
    http.Response? response;
    final requests = const ['overpass-api.de', 'overpass.kumi.systems'].map((
      host,
    ) async {
      try {
        return await _client
            .get(
              Uri.https(host, '/api/interpreter', {'data': query}),
              headers: const {'Accept': 'application/json'},
            )
            .timeout(const Duration(seconds: 6));
      } catch (_) {
        return null;
      }
    });
    final responses = await Future.wait(requests);
    for (final candidate in responses) {
      if (candidate != null && candidate.statusCode == 200) {
        response = candidate;
        break;
      }
    }
    final venues = <PubVenue>[];

    if (response != null && response.statusCode == 200) {
      final result = jsonDecode(response.body) as Map<String, dynamic>;
      final elements = (result['elements'] as List<dynamic>? ?? const []);
      venues.addAll(
        elements
            .whereType<Map<String, dynamic>>()
            .map(PubVenue.fromOverpass)
            .where((venue) => venue.latitude != 0 && venue.longitude != 0),
      );
    }

    if (venues.isEmpty) {
      try {
        final fallbackUri =
            Uri.https('nominatim.openstreetmap.org', '/search', {
              'q': 'pub and bar in ${city.name}',
              'format': 'json',
              'addressdetails': '1',
              'extratags': '1',
              'limit': '20',
            });
        final fallback = await _client
            .get(fallbackUri, headers: _headers)
            .timeout(const Duration(seconds: 6));
        if (fallback.statusCode == 200) {
          final rows = jsonDecode(fallback.body) as List<dynamic>;
          for (final row in rows.whereType<Map<String, dynamic>>()) {
            final lat = double.tryParse(row['lat']?.toString() ?? '');
            final lon = double.tryParse(row['lon']?.toString() ?? '');
            if (lat == null || lon == null) continue;
            final name = (row['name'] as String?)?.trim();
            final display = (row['display_name'] as String?)
                ?.split(',')
                .first
                .trim();
            final chosenName = (name?.isNotEmpty ?? false)
                ? name!
                : (display?.isNotEmpty ?? false ? display! : 'Unnamed Venue');
            final category = chosenName.toLowerCase().contains('pub')
                ? 'PUB'
                : 'BAR';
            venues.add(
              PubVenue(
                id: 'nominatim-${row['place_id']}',
                name: chosenName,
                category: category,
                latitude: lat,
                longitude: lon,
              ),
            );
          }
        }
      } catch (_) {
        // Keep an empty list so the UI can report a refreshable API failure.
      }
    }
    final unique = <String, PubVenue>{};
    for (final venue in venues) {
      unique.putIfAbsent(
        '${venue.name.toLowerCase()}-${venue.latitude}-${venue.longitude}',
        () => venue,
      );
    }
    return unique.values.toList();
  }
}
