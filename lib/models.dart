class PubCity {
  const PubCity({
    required this.name,
    required this.latitude,
    required this.longitude,
  });
  final String name;
  final double latitude;
  final double longitude;

  factory PubCity.fromNominatim(Map<String, dynamic> json) {
    return PubCity(
      name:
          (json['display_name'] as String?)?.split(',').first.trim() ??
          'Selected city',
      latitude: double.parse(json['lat'].toString()),
      longitude: double.parse(json['lon'].toString()),
    );
  }
}

class PubVenue {
  const PubVenue({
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

  factory PubVenue.fromOverpass(Map<String, dynamic> element) {
    final tags =
        (element['tags'] as Map<String, dynamic>? ?? const <String, dynamic>{});
    final center = element['center'] as Map<String, dynamic>?;
    final lat = element['lat'] ?? center?['lat'];
    final lon = element['lon'] ?? center?['lon'];
    final amenity = (tags['amenity'] as String?)?.toLowerCase() ?? 'bar';
    return PubVenue(
      id: element['id'].toString(),
      name: ((tags['name'] as String?)?.trim().isNotEmpty ?? false)
          ? (tags['name'] as String).trim()
          : (amenity == 'pub' ? 'Unnamed Pub' : 'Unnamed Bar'),
      category: amenity == 'pub' ? 'PUB' : 'BAR',
      latitude: (lat is num) ? lat.toDouble() : 0,
      longitude: (lon is num) ? lon.toDouble() : 0,
    );
  }
}
