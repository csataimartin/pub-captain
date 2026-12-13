import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'tour_models.dart';

const _configuredApiBase = String.fromEnvironment(
  'PUBCAPTAIN_API_BASE_URL',
  defaultValue: '',
);
const _configuredPublicUrl = String.fromEnvironment(
  'PUBCAPTAIN_PUBLIC_URL',
  defaultValue: '',
);

class TourApiException implements Exception {
  const TourApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PubTourRepository {
  PubTourRepository({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  String? _ownerToken;

  Uri get _apiBase {
    if (kIsWeb) return Uri.base.resolve('/api/');
    if (_configuredApiBase.isEmpty) {
      throw const TourApiException(
        'Configure PUBCAPTAIN_API_BASE_URL to use pub tours on mobile.',
      );
    }
    final base = Uri.parse(_configuredApiBase);
    return base.path.endsWith('/') ? base : base.replace(path: '${base.path}/');
  }

  Future<String> _getOwnerToken() async {
    if (_ownerToken != null) return _ownerToken!;
    final preferences = await SharedPreferences.getInstance();
    var token = preferences.getString('pub_tour_owner_token');
    if (token == null || token.length < 32) {
      final random = Random.secure();
      token = List<int>.generate(
        32,
        (_) => random.nextInt(256),
      ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      await preferences.setString('pub_tour_owner_token', token);
    }
    _ownerToken = token;
    return token;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, Object?>? query,
    Object? body,
    bool ownerRequired = true,
  }) async {
    final uri = _apiBase
        .resolve(path)
        .replace(
          queryParameters: query?.map((key, value) => MapEntry(key, '$value')),
        );
    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': 'PubCaptain/1.0',
    };
    headers.addAll({if (ownerRequired) 'X-Tour-Owner': await _getOwnerToken()});
    if (body != null) headers['Content-Type'] = 'application/json';
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 60));
    final decoded = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw TourApiException(
        (decoded['error'] as String?) ??
            'Tour service failed (${response.statusCode}).',
      );
    }
    return decoded;
  }

  Future<List<PubVenue>> nearbyVenues({
    required double latitude,
    required double longitude,
    required int radius,
  }) async {
    final response = await _request(
      'tours.php',
      query: {
        'resource': 'venues',
        'latitude': latitude,
        'longitude': longitude,
        'radius': radius,
      },
      ownerRequired: false,
    );
    return (response['venues'] as List<dynamic>).map((item) {
      final json = item as Map<String, dynamic>;
      return PubVenue(
        id: json['id'] as String,
        name: json['name'] as String,
        category: json['category'] as String,
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
      );
    }).toList();
  }

  Future<List<PubTour>> listTours() async {
    final response = await _request('tours');
    return (response['tours'] as List<dynamic>)
        .map((tour) => PubTour.fromJson(tour as Map<String, dynamic>))
        .toList();
  }

  Future<PubTour> getTour(String id) async {
    final response = await _request('tours/$id', ownerRequired: false);
    return PubTour.fromJson(response);
  }

  Future<PubTour> createTour({
    required String name,
    required String mode,
    required TourPoint start,
    required DateTime startTime,
    required int radius,
    required double maxWalkingDistance,
    int? stopCount,
    List<String> pubIds = const [],
  }) async {
    final body = <String, Object?>{
      'name': name,
      'mode': mode,
      'startLocation': {
        'name': start.name,
        'latitude': start.latitude,
        'longitude': start.longitude,
      },
      'startTime': startTime.toUtc().toIso8601String(),
      'radius': radius,
      'maxWalkingDistance': maxWalkingDistance,
      'pubIds': pubIds,
    };
    if (stopCount != null) body['stopCount'] = stopCount;
    final response = await _request('tours', method: 'POST', body: body);
    return PubTour.fromJson(response);
  }

  Future<PubTour> updateStops(
    String id,
    List<String> pubIds, {
    String? name,
  }) async {
    final body = <String, Object?>{'pubIds': pubIds};
    if (name != null) body['name'] = name;
    final response = await _request(
      'tours/$id/stops',
      method: 'PUT',
      body: body,
    );
    return PubTour.fromJson(response);
  }

  Future<PubTour> recalculateRoute(String id) async {
    final response = await _request('tours/$id/route', method: 'POST');
    return PubTour.fromJson(response);
  }

  Future<void> deleteTour(String id) async {
    await _request('tours/$id', method: 'DELETE');
  }

  Uri shareUri(String id) {
    if (kIsWeb) {
      return Uri.base.replace(
        queryParameters: {...Uri.base.queryParameters, 'tour': id},
      );
    }
    if (_configuredPublicUrl.isEmpty) {
      throw const TourApiException(
        'Configure PUBCAPTAIN_PUBLIC_URL to create share links on mobile.',
      );
    }
    return Uri.parse(_configuredPublicUrl).replace(
      queryParameters: {
        ...Uri.parse(_configuredPublicUrl).queryParameters,
        'tour': id,
      },
    );
  }
}
