<?php
require __DIR__ . '/config.php';

$overpassAvailable = pc_http_post(
  'https://overpass-api.de/api/interpreter',
  ['data' => '[out:json][timeout:5];node(46.2546312,20.1486016,46.2556312,20.1496016);out;'],
  8
) !== null;
$nominatimAvailable = pc_http_get(
  'https://nominatim.openstreetmap.org/search?' . http_build_query([
    'q' => 'Szeged',
    'format' => 'json',
    'limit' => '1',
  ])
) !== null;
pc_send_json(200, [
  'status' => 'ok',
  'app' => 'PubCaptain',
  'version' => '1.0',
  'curl' => function_exists('curl_init'),
  'cacheWritable' => is_writable(PUBCAPTAIN_CACHE_DIR),
  'mbstring' => function_exists('mb_substr'),
  'overpass' => $overpassAvailable,
  'nominatim' => $nominatimAvailable,
]);
