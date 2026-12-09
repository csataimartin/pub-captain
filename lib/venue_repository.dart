import 'models.dart';

abstract interface class VenueRepository {
  Future<List<PubCity>> searchCities(String query);
  Future<PubCity?> reverseCity(double latitude, double longitude);
  Future<List<PubVenue>> fetchNearbyVenues(PubCity city);
}
