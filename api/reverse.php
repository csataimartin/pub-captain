<?php
require __DIR__ . '/config.php';

if (!pc_rate_limit('reverse', 30, 60)) pc_send_json(429, ['error' => 'Too many location requests']);
$lat = filter_input(INPUT_GET, 'lat', FILTER_VALIDATE_FLOAT);
$lon = filter_input(INPUT_GET, 'lon', FILTER_VALIDATE_FLOAT);
if ($lat === false || $lon === false) pc_send_json(400, ['error' => 'Valid lat and lon are required']);

$parts = ['lat' => round((float) $lat, 4), 'lon' => round((float) $lon, 4)];
$cached = pc_cache_read('reverse', $parts, PUBCAPTAIN_CITY_TTL);
if ($cached !== null) pc_send_json(200, $cached);

$url = 'https://nominatim.openstreetmap.org/reverse?' . http_build_query([
  'lat' => (string) $lat,
  'lon' => (string) $lon,
  'format' => 'json',
  'zoom' => '10',
  'addressdetails' => '1',
]);
$row = pc_http_get($url);
if ($row === null) pc_send_json(502, ['error' => 'Reverse geocoding unavailable']);
$address = $row['address'] ?? [];
$name = $address['city'] ?? $address['town'] ?? $address['village'] ?? $address['municipality'] ?? null;
if (!is_string($name) || $name === '') pc_send_json(404, ['error' => 'City not found']);

$result = ['name' => $name, 'latitude' => (float) $lat, 'longitude' => (float) $lon];
pc_cache_write('reverse', $parts, $result);
pc_send_json(200, $result);
