<?php
require __DIR__ . '/config.php';

if (!pc_rate_limit('venues', 30, 60)) pc_send_json(429, ['error' => 'Too many venue requests']);
$lat = filter_input(INPUT_GET, 'lat', FILTER_VALIDATE_FLOAT);
$lon = filter_input(INPUT_GET, 'lon', FILTER_VALIDATE_FLOAT);
$name = pc_clean_param('city', 120);
if ($lat === false || $lon === false) pc_send_json(400, ['error' => 'Valid lat and lon are required']);

$lat = round((float) $lat, 5);
$lon = round((float) $lon, 5);
$parts = ['lat' => $lat, 'lon' => $lon];
$fresh = pc_clean_param('fresh', 2) === '1';
if (!$fresh) {
  $cached = pc_cache_read('venues', $parts, PUBCAPTAIN_VENUE_TTL);
  if ($cached !== null) pc_send_json(200, $cached);
}

$query = '[out:json][timeout:15];(nwr["amenity"="pub"](around:5000,' . $lat . ',' . $lon . ');nwr["amenity"="bar"](around:5000,' . $lat . ',' . $lon . '););out center tags;';
$data = null;
foreach (['https://overpass-api.de/api/interpreter', 'https://overpass.kumi.systems/api/interpreter'] as $endpoint) {
  $data = pc_http_post($endpoint, ['data' => $query], 12);
  if ($data !== null) break;
  $url = $endpoint . '?' . http_build_query(['data' => $query]);
  $data = pc_http_get($url);
  if ($data !== null) break;
}

$venues = [];
if ($data !== null) {
  foreach (($data['elements'] ?? []) as $element) {
    $tags = $element['tags'] ?? [];
    $center = $element['center'] ?? null;
    $venueLat = isset($element['lat']) ? (float) $element['lat'] : ($center['lat'] ?? null);
    $venueLon = isset($element['lon']) ? (float) $element['lon'] : ($center['lon'] ?? null);
    if ($venueLat === null || $venueLon === null) continue;
    $amenity = strtolower((string) ($tags['amenity'] ?? 'bar'));
    $venueName = trim((string) ($tags['name'] ?? ''));
    if ($venueName === '') $venueName = $amenity === 'pub' ? 'Unnamed Pub' : 'Unnamed Bar';
    $venues[] = [
      'id' => (string) ($element['id'] ?? uniqid('osm-', true)),
      'name' => $venueName,
      'category' => $amenity === 'pub' ? 'PUB' : 'BAR',
      'latitude' => (float) $venueLat,
      'longitude' => (float) $venueLon,
    ];
  }
}

$unique = [];
foreach ($venues as $venue) {
  $key = mb_strtolower($venue['name']) . '|' . $venue['latitude'] . '|' . $venue['longitude'];
  $unique[$key] = $venue;
}
$venues = array_values($unique);

$nominatimAvailable = false;

if (count($venues) === 0) {
  $latitudeDelta = 0.045;
  $longitudeDelta = 0.045;
  $west = $lon - $longitudeDelta;
  $east = $lon + $longitudeDelta;
  $south = $lat - $latitudeDelta;
  $north = $lat + $latitudeDelta;

  foreach ([['pub', 'PUB'], ['bar', 'BAR']] as $search) {
    $fallbackUrl = 'https://nominatim.openstreetmap.org/search?' . http_build_query([
      'q' => $search[0],
      'format' => 'json',
      'addressdetails' => '1',
      'extratags' => '1',
      'limit' => '50',
      'bounded' => '1',
      'viewbox' => $west . ',' . $north . ',' . $east . ',' . $south,
    ]);
    $rows = pc_http_get($fallbackUrl);
    if ($rows === null) continue;
    $nominatimAvailable = true;

    foreach ($rows as $row) {
      $venueLat = isset($row['lat']) ? (float) $row['lat'] : null;
      $venueLon = isset($row['lon']) ? (float) $row['lon'] : null;
      if ($venueLat === null || $venueLon === null) continue;

      $distance = 6371000 * acos(max(-1, min(1,
        sin(deg2rad($lat)) * sin(deg2rad($venueLat)) +
        cos(deg2rad($lat)) * cos(deg2rad($venueLat)) * cos(deg2rad($venueLon - $lon))
      )));
      if ($distance > 5000) continue;

      $venueName = trim((string) ($row['name'] ?? ''));
      if ($venueName === '') {
        $display = (string) ($row['display_name'] ?? 'Unnamed Venue');
        $venueName = trim(explode(',', $display)[0]);
      }
      $venues[] = [
        'id' => 'nominatim-' . ($row['place_id'] ?? uniqid()),
        'name' => $venueName,
        'category' => $search[1],
        'latitude' => $venueLat,
        'longitude' => $venueLon,
      ];
    }
  }
}

$unique = [];
foreach ($venues as $venue) {
  $key = mb_strtolower($venue['name']) . '|' . $venue['latitude'] . '|' . $venue['longitude'];
  $unique[$key] = $venue;
}
$venues = array_values($unique);
if (count($venues) > 0) {
  $response = ['venues' => $venues];
  pc_cache_write('venues', $parts, $response);
  pc_send_json(200, $response);
}
$response = [
  'venues' => [],
  'diagnostics' => [
    'overpass' => $data !== null,
    'nominatim' => $nominatimAvailable,
  ],
];
pc_send_json(200, $response);
