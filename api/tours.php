<?php
require __DIR__ . '/config.php';
require __DIR__ . '/tour_planner.php';

header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS');
header('Access-Control-Allow-Headers: Accept, Content-Type, X-Tour-Owner');
if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
  http_response_code(204);
  exit;
}

function pc_tour_owner(): string {
  return trim((string) ($_SERVER['HTTP_X_TOUR_OWNER'] ?? ''));
}

function pc_tour_dir(): string {
  return PUBCAPTAIN_CACHE_DIR . '/tours';
}

function pc_tour_path(string $id): string {
  if (!preg_match('/^[a-f0-9]{32}$/', $id)) pc_send_json(404, ['error' => 'Tour not found']);
  return pc_tour_dir() . '/' . $id . '.json';
}

function pc_tour_read(string $id): ?array {
  $path = pc_tour_path($id);
  if (!is_file($path)) return null;
  $data = json_decode((string) file_get_contents($path), true);
  return is_array($data) ? $data : null;
}

function pc_tour_save(array $tour): void {
  $directory = pc_tour_dir();
  if (!is_dir($directory) && !mkdir($directory, 0755, true) && !is_dir($directory)) {
    pc_send_json(500, ['error' => 'Tour storage is unavailable']);
  }
  if (!is_writable($directory)) pc_send_json(500, ['error' => 'Tour storage is not writable']);
  $path = pc_tour_path($tour['id']);
  $lock = fopen($path . '.lock', 'c');
  if ($lock === false || !flock($lock, LOCK_EX)) pc_send_json(500, ['error' => 'Could not lock tour storage']);
  $temporary = $path . '.tmp-' . bin2hex(random_bytes(6));
  $written = file_put_contents($temporary, json_encode($tour, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), LOCK_EX);
  if ($written === false || !rename($temporary, $path)) {
    if (is_file($temporary)) unlink($temporary);
    flock($lock, LOCK_UN);
    fclose($lock);
    pc_send_json(500, ['error' => 'Could not save tour']);
  }
  flock($lock, LOCK_UN);
  fclose($lock);
}

function pc_tour_body(): array {
  $body = json_decode((string) file_get_contents('php://input'), true);
  if (!is_array($body)) pc_send_json(400, ['error' => 'A valid JSON request body is required']);
  return $body;
}

function pc_tour_number(array $data, string $key, float $minimum, float $maximum): float {
  $value = $data[$key] ?? null;
  if (!is_numeric($value) || !is_finite((float) $value) ||
      (float) $value < $minimum || (float) $value > $maximum) {
    pc_send_json(400, ['error' => 'Invalid ' . $key]);
  }
  return (float) $value;
}

function pc_tour_point(array $data, string $latitudeKey = 'latitude', string $longitudeKey = 'longitude'): array {
  return [
    'latitude' => pc_tour_number($data, $latitudeKey, -90, 90),
    'longitude' => pc_tour_number($data, $longitudeKey, -180, 180),
  ];
}

function pc_tour_venues(array $start, int $radius): array {
  $parts = [round($start['latitude'], 5), round($start['longitude'], 5), $radius];
  $cached = pc_cache_read('tour-venues', $parts, PUBCAPTAIN_VENUE_TTL);
  if ($cached !== null) return $cached;
  $query = '[out:json][timeout:25];(nwr["amenity"="pub"](around:' . $radius . ',' .
    $start['latitude'] . ',' . $start['longitude'] . ');nwr["amenity"="bar"](around:' .
    $radius . ',' . $start['latitude'] . ',' . $start['longitude'] . '););out center tags;';
  $data = null;
  foreach (['https://overpass-api.de/api/interpreter', 'https://overpass.kumi.systems/api/interpreter'] as $endpoint) {
    $data = pc_http_post($endpoint, ['data' => $query], 25);
    if ($data !== null) break;
    $data = pc_http_get($endpoint . '?' . http_build_query(['data' => $query]));
    if ($data !== null) break;
  }
  $venues = [];
  foreach (($data['elements'] ?? []) as $element) {
    $tags = $element['tags'] ?? [];
    $center = $element['center'] ?? [];
    $latitude = $element['lat'] ?? ($center['lat'] ?? null);
    $longitude = $element['lon'] ?? ($center['lon'] ?? null);
    if (!is_numeric($latitude) || !is_numeric($longitude)) continue;
    $category = strtolower((string) ($tags['amenity'] ?? 'bar'));
    $name = trim((string) ($tags['name'] ?? ''));
    $venues[] = [
      'id' => (string) ($element['type'] ?? 'osm') . ':' . (string) ($element['id'] ?? ''),
      'name' => $name !== '' ? $name : ($category === 'pub' ? 'Unnamed Pub' : 'Unnamed Bar'),
      'category' => $category === 'pub' ? 'PUB' : 'BAR',
      'latitude' => (float) $latitude,
      'longitude' => (float) $longitude,
    ];
  }
  $nominatimAvailable = false;
  if (count($venues) === 0) {
    $latitudeDelta = $radius / 111320;
    $longitudeDelta = min(180.0, $radius / (111320 * max(0.01, cos(deg2rad($start['latitude'])))));
    $west = max(-180.0, $start['longitude'] - $longitudeDelta);
    $east = min(180.0, $start['longitude'] + $longitudeDelta);
    $south = max(-90.0, $start['latitude'] - $latitudeDelta);
    $north = min(90.0, $start['latitude'] + $latitudeDelta);
    foreach ([['pub', 'PUB'], ['bar', 'BAR']] as $search) {
      $rows = pc_http_get('https://nominatim.openstreetmap.org/search?' . http_build_query([
        'q' => $search[0],
        'format' => 'json',
        'addressdetails' => '1',
        'limit' => '50',
        'bounded' => '1',
        'viewbox' => $west . ',' . $north . ',' . $east . ',' . $south,
      ]));
      if ($rows === null) continue;
      $nominatimAvailable = true;
      foreach ($rows as $row) {
        $latitude = $row['lat'] ?? null;
        $longitude = $row['lon'] ?? null;
        if (!is_numeric($latitude) || !is_numeric($longitude)) continue;
        $venue = ['latitude' => (float) $latitude, 'longitude' => (float) $longitude];
        if (pc_tour_distance($start, $venue) > $radius) continue;
        $name = trim((string) ($row['name'] ?? ''));
        if ($name === '') $name = trim(explode(',', (string) ($row['display_name'] ?? 'Unnamed Venue'))[0]);
        $venues[] = [
          'id' => 'nominatim-' . (string) ($row['place_id'] ?? uniqid()),
          'name' => $name !== '' ? $name : 'Unnamed Venue',
          'category' => $search[1],
          'latitude' => $venue['latitude'],
          'longitude' => $venue['longitude'],
        ];
      }
    }
  }
  if ($data === null && !$nominatimAvailable) pc_send_json(502, ['error' => 'Pub search is temporarily unavailable']);
  if (count($venues) > 0) pc_cache_write('tour-venues', $parts, $venues);
  return $venues;
}

function pc_tour_route(array $start, array $stops, string $startTime): array {
  $points = array_merge([$start], array_map(static fn($stop) => [
    'latitude' => $stop['latitude'],
    'longitude' => $stop['longitude'],
  ], $stops));
  $apiKey = trim((string) getenv('ORS_API_KEY'));
  $coordinates = array_map(static fn($point) => [(float) $point['longitude'], (float) $point['latitude']], $points);
  $route = null;
  $legs = [];
  if ($apiKey !== '') {
    $ch = curl_init('https://api.openrouteservice.org/v2/directions/foot-walking/geojson');
    curl_setopt_array($ch, [
      CURLOPT_RETURNTRANSFER => true,
      CURLOPT_POST => true,
      CURLOPT_POSTFIELDS => json_encode(['coordinates' => $coordinates]),
      CURLOPT_CONNECTTIMEOUT => 8,
      CURLOPT_TIMEOUT => 25,
      CURLOPT_HTTPHEADER => [
        'Authorization: ' . $apiKey,
        'Content-Type: application/json',
        'Accept: application/json',
        'User-Agent: ' . PUBCAPTAIN_USER_AGENT,
      ],
    ]);
    $response = curl_exec($ch);
    $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);
    if ($response !== false && $status >= 200 && $status < 300) {
      $json = json_decode((string) $response, true);
      $feature = $json['features'][0] ?? null;
      $summary = $feature['properties']['summary'] ?? null;
      $geometry = $feature['geometry']['coordinates'] ?? null;
      if (is_array($summary) && is_array($geometry)) {
        foreach (($feature['properties']['segments'] ?? []) as $segment) {
          if (isset($segment['distance'], $segment['duration'])) {
            $legs[] = [
              'distance' => (float) $segment['distance'],
              'duration' => (float) $segment['duration'],
            ];
          }
        }
        $route = [
          'coordinates' => $geometry,
          'totalDistance' => (float) $summary['distance'],
          'totalDuration' => (float) $summary['duration'],
          'provider' => 'openrouteservice',
        ];
      }
    }
  }
  if ($route === null) {
    $geometry = [];
    $distance = 0.0;
    $duration = 0.0;
    $legs = [];
    for ($index = 0; $index < count($points); $index++) {
      $point = $points[$index];
      $geometry[] = [(float) $point['longitude'], (float) $point['latitude']];
      if ($index > 0) {
        $legDistance = pc_tour_distance($points[$index - 1], $point) * 1.3;
        $distance += $legDistance;
        $legDuration = $legDistance / 1.25;
        $duration += $legDuration;
        $legs[] = ['distance' => $legDistance, 'duration' => $legDuration];
      }
    }
    $route = [
      'coordinates' => $geometry,
      'totalDistance' => $distance,
      'totalDuration' => $duration,
      'provider' => 'estimate',
      'warning' => $apiKey === '' ? 'Walking directions are not configured; distances are estimates.' : 'Walking directions are unavailable; distances are estimates.',
    ];
  }
  if (count($legs) !== count($stops)) {
    $legDistance = $route['totalDistance'] / max(1, count($stops));
    $legDuration = $route['totalDuration'] / max(1, count($stops));
    $legs = array_fill(0, count($stops), [
      'distance' => $legDistance,
      'duration' => $legDuration,
    ]);
  }

  $arrival = strtotime($startTime);
  if ($arrival === false) $arrival = time();
  foreach ($stops as $index => &$stop) {
    $arrival += (int) round($legs[$index]['duration'] ?? (
      $route['totalDuration'] / max(1, count($points) - 1)
    ));
    $stop['estimatedArrival'] = gmdate('c', $arrival);
    $arrival += 45 * 60;
  }
  unset($stop);
  $route['legs'] = $legs;
  $route['stops'] = $stops;
  return $route;
}

function pc_tour_with_route(array $tour): array {
  $route = pc_tour_route($tour['startLocation'], $tour['stops'], $tour['startTime']);
  $tour['stops'] = $route['stops'];
  unset($route['stops']);
  $tour['route'] = $route;
  $tour['updatedAt'] = gmdate('c');
  return $tour;
}

function pc_tour_stops_from_ids(array $ids, array $venues, array $start, int $radius): array {
  if (count($ids) < 1 || count($ids) > 12) pc_send_json(400, ['error' => 'A tour must have between 1 and 12 stops']);
  $available = [];
  foreach ($venues as $venue) $available[(string) $venue['id']] = $venue;
  $stops = [];
  $seen = [];
  foreach ($ids as $id) {
    $id = (string) $id;
    if (isset($seen[$id])) continue;
    if (!isset($available[$id])) pc_send_json(400, ['error' => 'A selected pub is no longer available. Refresh the list and try again.']);
    $venue = $available[$id];
    if (pc_tour_distance($start, $venue) > $radius) pc_send_json(400, ['error' => 'A selected pub is outside the chosen area']);
    $seen[$id] = true;
    $stops[] = $venue;
  }
  if (count($stops) === 0) pc_send_json(400, ['error' => 'Add at least one pub to the tour']);
  return $stops;
}

if (!pc_rate_limit('tours', 60, 60)) pc_send_json(429, ['error' => 'Too many tour requests']);
$method = $_SERVER['REQUEST_METHOD'];
$id = trim((string) ($_GET['id'] ?? ''));
$owner = pc_tour_owner();

if ($method === 'GET' && ($_GET['resource'] ?? '') === 'venues') {
  $start = pc_tour_point($_GET);
  $radius = (int) pc_tour_number($_GET, 'radius', 500, 20000);
  pc_send_json(200, ['venues' => pc_tour_venues($start, $radius)]);
}

if ($method === 'GET' && $id === '') {
  if ($owner === '') pc_send_json(401, ['error' => 'Tour owner token is required']);
  $tours = [];
  foreach (glob(pc_tour_dir() . '/*.json') ?: [] as $path) {
    $tour = json_decode((string) file_get_contents($path), true);
    if (is_array($tour) && hash_equals((string) ($tour['ownerId'] ?? ''), $owner)) {
      unset($tour['ownerId']);
      $tours[] = $tour;
    }
  }
  usort($tours, static fn($a, $b) => strcmp($b['updatedAt'], $a['updatedAt']));
  pc_send_json(200, ['tours' => $tours]);
}

if ($method === 'GET' && $id !== '') {
  $tour = pc_tour_read($id);
  if ($tour === null) pc_send_json(404, ['error' => 'Tour not found']);
  unset($tour['ownerId']);
  pc_send_json(200, $tour);
}

if ($method === 'POST' && $id === '') {
  if ($owner === '' || strlen($owner) < 32) pc_send_json(401, ['error' => 'A valid tour owner token is required']);
  $body = pc_tour_body();
  $mode = $body['mode'] ?? '';
  if (!in_array($mode, ['auto', 'manual'], true)) pc_send_json(400, ['error' => 'Mode must be auto or manual']);
  $startData = $body['startLocation'] ?? null;
  if (!is_array($startData)) pc_send_json(400, ['error' => 'startLocation is required']);
  $start = pc_tour_point($startData);
  $radius = (int) pc_tour_number($body, 'radius', 500, 20000);
  $venues = pc_tour_venues($start, $radius);
  if ($mode === 'auto') {
    $count = (int) pc_tour_number($body, 'stopCount', 1, 12);
    try {
      $stops = pc_tour_plan($venues, $start, $count, $radius);
    } catch (DomainException $error) {
      pc_send_json(422, ['error' => $error->getMessage()]);
    }
  } else {
    $pubIds = $body['pubIds'] ?? [];
    if (!is_array($pubIds)) pc_send_json(400, ['error' => 'pubIds must be a list']);
    $stops = pc_tour_stops_from_ids($pubIds, $venues, $start, $radius);
  }
  $maxWalkingDistance = pc_tour_number($body, 'maxWalkingDistance', 500, 50000);
  $startTimestamp = strtotime((string) ($body['startTime'] ?? ''));
  if ($startTimestamp === false) pc_send_json(400, ['error' => 'A valid startTime is required']);
  $tour = [
    'id' => bin2hex(random_bytes(16)),
    'ownerId' => $owner,
    'name' => trim(substr((string) ($body['name'] ?? ''), 0, 80)) ?: 'My pub tour',
    'mode' => $mode,
    'startLocation' => array_merge($start, ['name' => trim(substr((string) ($startData['name'] ?? 'Starting point'), 0, 120))]),
    'startTime' => date(DATE_ATOM, $startTimestamp),
    'radius' => $radius,
    'maxWalkingDistance' => $maxWalkingDistance,
    'createdAt' => gmdate('c'),
    'updatedAt' => gmdate('c'),
    'stops' => $stops,
  ];
  $tour = pc_tour_with_route($tour);
  if ($tour['route']['totalDistance'] > $maxWalkingDistance) pc_send_json(422, ['error' => 'The route exceeds your maximum walking distance. Increase the limit or choose fewer stops.']);
  pc_tour_save($tour);
  unset($tour['ownerId']);
  pc_send_json(201, $tour);
}

if ($id === '') pc_send_json(405, ['error' => 'Unsupported tour operation']);
$tour = pc_tour_read($id);
if ($tour === null) pc_send_json(404, ['error' => 'Tour not found']);
if ($owner === '' || !hash_equals((string) $tour['ownerId'], $owner)) {
  pc_send_json(403, ['error' => 'Only the tour owner can change or delete this tour']);
}

if ($method === 'PUT' && ($_GET['action'] ?? '') === 'stops') {
  $body = pc_tour_body();
  $ids = $body['pubIds'] ?? [];
  if (!is_array($ids)) pc_send_json(400, ['error' => 'pubIds must be a list']);
  $venues = pc_tour_venues($tour['startLocation'], (int) $tour['radius']);
  $tour['stops'] = pc_tour_stops_from_ids($ids, $venues, $tour['startLocation'], (int) $tour['radius']);
  if (isset($body['name'])) $tour['name'] = trim(substr((string) $body['name'], 0, 80)) ?: 'My pub tour';
  $tour = pc_tour_with_route($tour);
  if ($tour['route']['totalDistance'] > $tour['maxWalkingDistance']) pc_send_json(422, ['error' => 'The route exceeds your maximum walking distance. Increase the limit or choose fewer stops.']);
  pc_tour_save($tour);
  unset($tour['ownerId']);
  pc_send_json(200, $tour);
}

if ($method === 'POST' && ($_GET['action'] ?? '') === 'route') {
  $tour = pc_tour_with_route($tour);
  pc_tour_save($tour);
  unset($tour['ownerId']);
  pc_send_json(200, $tour);
}

if ($method === 'DELETE') {
  $path = pc_tour_path($id);
  if (!unlink($path)) pc_send_json(500, ['error' => 'Could not delete tour']);
  pc_send_json(200, ['deleted' => true]);
}

pc_send_json(405, ['error' => 'Unsupported tour operation']);
