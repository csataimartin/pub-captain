class PubTour {
  const PubTour({
    required this.id,
    required this.name,
    required this.mode,
    required this.startLocation,
    required this.startTime,
    required this.stops,
    required this.route,
    required this.radius,
    required this.maxWalkingDistance,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String mode;
  final TourPoint startLocation;
  final DateTime startTime;
  final List<TourStop> stops;
  final TourRoute route;
  final int radius;
  final double maxWalkingDistance;
  final DateTime updatedAt;

  factory PubTour.fromJson(Map<String, dynamic> json) => PubTour(
    id: json['id'] as String,
    name: json['name'] as String,
    mode: json['mode'] as String,
    startLocation: TourPoint.fromJson(
      json['startLocation'] as Map<String, dynamic>,
    ),
    startTime: DateTime.parse(json['startTime'] as String),
    stops: (json['stops'] as List<dynamic>)
        .map((stop) => TourStop.fromJson(stop as Map<String, dynamic>))
        .toList(),
    route: TourRoute.fromJson(json['route'] as Map<String, dynamic>),
    radius: (json['radius'] as num).toInt(),
    maxWalkingDistance: (json['maxWalkingDistance'] as num).toDouble(),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
  );
}

class TourPoint {
  const TourPoint({
    required this.latitude,
    required this.longitude,
    this.name = '',
  });

  final double latitude;
  final double longitude;
  final String name;

  factory TourPoint.fromJson(Map<String, dynamic> json) => TourPoint(
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    name: (json['name'] as String?) ?? '',
  );
}

class TourStop {
  const TourStop({
    required this.id,
    required this.name,
    required this.category,
    required this.latitude,
    required this.longitude,
    this.estimatedArrival,
  });

  final String id;
  final String name;
  final String category;
  final double latitude;
  final double longitude;
  final DateTime? estimatedArrival;

  factory TourStop.fromJson(Map<String, dynamic> json) => TourStop(
    id: json['id'] as String,
    name: json['name'] as String,
    category: json['category'] as String,
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    estimatedArrival: json['estimatedArrival'] is String
        ? DateTime.parse(json['estimatedArrival'] as String)
        : null,
  );
}

class TourRoute {
  const TourRoute({
    required this.coordinates,
    required this.legs,
    required this.totalDistance,
    required this.totalDuration,
    required this.provider,
    this.warning,
  });

  final List<TourPoint> coordinates;
  final List<TourLeg> legs;
  final double totalDistance;
  final double totalDuration;
  final String provider;
  final String? warning;

  factory TourRoute.fromJson(Map<String, dynamic> json) => TourRoute(
    coordinates: (json['coordinates'] as List<dynamic>).map((point) {
      final values = point as List<dynamic>;
      return TourPoint(
        longitude: (values[0] as num).toDouble(),
        latitude: (values[1] as num).toDouble(),
      );
    }).toList(),
    legs: (json['legs'] as List<dynamic>? ?? const [])
        .map((leg) => TourLeg.fromJson(leg as Map<String, dynamic>))
        .toList(),
    totalDistance: (json['totalDistance'] as num).toDouble(),
    totalDuration: (json['totalDuration'] as num).toDouble(),
    provider: json['provider'] as String,
    warning: json['warning'] as String?,
  );
}

class TourLeg {
  const TourLeg({required this.distance, required this.duration});

  final double distance;
  final double duration;

  factory TourLeg.fromJson(Map<String, dynamic> json) => TourLeg(
    distance: (json['distance'] as num).toDouble(),
    duration: (json['duration'] as num).toDouble(),
  );
}
