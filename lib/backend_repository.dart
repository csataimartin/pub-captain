import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'venue_repository.dart';

class PubCaptainBackendRepository implements VenueRepository {
  PubCaptainBackendRepository({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;

  Uri _api(String path, [Map<String, dynamic>? query]) {
    final base = Uri.base;
    final root = base.resolve('/api/$path');
    return query == null
        ? root
        : root.replace(
            queryParameters: query.map(
              (key, value) => MapEntry(key, value.toString()),
            ),
          );
  }

  Map<String, String> get _headers => const {
    'Accept': 'application/json',
    'User-Agent': 'PubCaptain/1.0',
  };

  @override
  Future<List<PubCity>> searchCities(String query) async {
    final response = await _client
        .get(_api('cities.php', {'q': query}), headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return const [];
    final rows = jsonDecode(response.body);
    if (rows is! List) return const [];
    return rows
        .whereType<Map<String, dynamic>>()
        .map(
          (row) => PubCity(
            name: row['name'].toString(),
            latitude: (row['latitude'] as num).toDouble(),
            longitude: (row['longitude'] as num).toDouble(),
          ),
        )
        .toList();
  }

  @override
  Future<PubCity?> reverseCity(double latitude, double longitude) async {
    final response = await _client
        .get(
          _api('reverse.php', {
            'lat': latitude.toString(),
            'lon': longitude.toString(),
          }),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return null;
    final row = jsonDecode(response.body);
    if (row is! Map<String, dynamic>) return null;
    return PubCity(
      name: row['name'].toString(),
      latitude: (row['latitude'] as num).toDouble(),
      longitude: (row['longitude'] as num).toDouble(),
    );
  }

  @override
  Future<List<PubVenue>> fetchNearbyVenues(PubCity city) async {
    final response = await _client
        .get(
          _api('venues.php', {
            'lat': city.latitude.toString(),
            'lon': city.longitude.toString(),
            'city': city.name,
          }),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) return const [];
    final result = jsonDecode(response.body);
    if (result is Map<String, dynamic>) {
      final rows = result['venues'];
      if (rows is List) {
        return rows
            .whereType<Map<String, dynamic>>()
            .map(
              (row) => PubVenue(
                id: row['id'].toString(),
                name: row['name'].toString(),
                category: row['category'].toString(),
                latitude: (row['latitude'] as num).toDouble(),
                longitude: (row['longitude'] as num).toDouble(),
              ),
            )
            .toList();
      }
    }
    return const [];
  }
}
