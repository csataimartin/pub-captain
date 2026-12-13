<?php

function pc_tour_distance(array $from, array $to): float {
  $earthRadius = 6371000.0;
  $lat1 = deg2rad((float) $from['latitude']);
  $lat2 = deg2rad((float) $to['latitude']);
  $deltaLat = $lat2 - $lat1;
  $deltaLon = deg2rad((float) $to['longitude'] - (float) $from['longitude']);
  $a = sin($deltaLat / 2) ** 2 + cos($lat1) * cos($lat2) * sin($deltaLon / 2) ** 2;
  return $earthRadius * 2 * atan2(sqrt($a), sqrt(max(0, 1 - $a)));
}

function pc_tour_plan(array $venues, array $start, int $count, float $radius): array {
  $unique = [];
  $seenIds = [];
  foreach ($venues as $venue) {
    if (!isset($venue['id'], $venue['latitude'], $venue['longitude'])) continue;
    $latitude = (float) $venue['latitude'];
    $longitude = (float) $venue['longitude'];
    if (!is_finite($latitude) || !is_finite($longitude) ||
        abs($latitude) > 90 || abs($longitude) > 180) continue;
    if (pc_tour_distance($start, $venue) > $radius) continue;
    $id = (string) $venue['id'];
    if (isset($seenIds[$id])) continue;
    $seenIds[$id] = true;
    $name = strtolower(trim((string) ($venue['name'] ?? '')));
    $key = $name !== ''
      ? $name . '|' . round($latitude, 6) . '|' . round($longitude, 6)
      : $id;
    $unique[$key] = $venue;
  }
  $candidates = array_values($unique);
  if (count($candidates) < $count) {
    throw new DomainException('Only ' . count($candidates) . ' unique pubs were found. Increase the radius or reduce the number of stops.');
  }

  $route = [];
  $remaining = $candidates;
  $current = $start;
  while (count($route) < $count) {
    $nearestIndex = 0;
    $nearestDistance = INF;
    foreach ($remaining as $index => $venue) {
      $distance = pc_tour_distance($current, $venue);
      if ($distance < $nearestDistance) {
        $nearestDistance = $distance;
        $nearestIndex = $index;
      }
    }
    $current = $remaining[$nearestIndex];
    $route[] = $current;
    array_splice($remaining, $nearestIndex, 1);
  }

  $improved = true;
  while ($improved) {
    $improved = false;
    for ($i = 0; $i < count($route) - 1; $i++) {
      for ($k = $i + 1; $k < count($route); $k++) {
        $before = $i === 0 ? $start : $route[$i - 1];
        $after = $k === count($route) - 1 ? null : $route[$k + 1];
        $oldDistance = pc_tour_distance($before, $route[$i]);
        $oldDistance += $after === null ? 0 : pc_tour_distance($route[$k], $after);
        $newDistance = pc_tour_distance($before, $route[$k]);
        $newDistance += $after === null ? 0 : pc_tour_distance($route[$i], $after);
        if ($newDistance + 0.01 < $oldDistance) {
          $route = array_merge(
            array_slice($route, 0, $i),
            array_reverse(array_slice($route, $i, $k - $i + 1)),
            array_slice($route, $k + 1)
          );
          $improved = true;
        }
      }
    }
  }
  return $route;
}
