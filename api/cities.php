<?php
require __DIR__ . '/config.php';

if (!pc_rate_limit('cities', 40, 60)) pc_send_json(429, ['error' => 'Too many city requests']);
$q = pc_clean_param('q', 120);
if (mb_strlen($q) < 2) pc_send_json(200, []);

$parts = ['q' => mb_strtolower($q)];
$cached = pc_cache_read('cities', $parts, PUBCAPTAIN_CITY_TTL);
if ($cached !== null) pc_send_json(200, $cached);

$url = 'https://nominatim.openstreetmap.org/search?' . http_build_query([
  'q' => $q,
  'format' => 'json',
  'addressdetails' => '1',
  'limit' => '8',
  'featuretype' => 'city',
]);
$rows = pc_http_get($url);
if ($rows === null) pc_send_json(502, ['error' => 'City search unavailable']);

$result = [];
foreach ($rows as $row) {
  if (!isset($row['lat'], $row['lon'])) continue;
  $display = (string) ($row['display_name'] ?? '');
  $name = trim(explode(',', $display)[0] ?? 'Selected city');
  $result[] = ['name' => $name, 'latitude' => (float) $row['lat'], 'longitude' => (float) $row['lon']];
}
pc_cache_write('cities', $parts, $result);
pc_send_json(200, $result);
