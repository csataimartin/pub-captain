<?php
require __DIR__ . '/../tour_planner.php';

function assert_same(int $expected, int $actual, string $message): void {
  if ($expected !== $actual) {
    fwrite(STDERR, $message . ': expected ' . $expected . ', got ' . $actual . PHP_EOL);
    exit(1);
  }
}

$start = ['latitude' => 47.4979, 'longitude' => 19.0402];
$venues = [
  ['id' => 'a', 'name' => 'A', 'latitude' => 47.4980, 'longitude' => 19.0402],
  ['id' => 'b', 'name' => 'B', 'latitude' => 47.4982, 'longitude' => 19.0403],
  ['id' => 'b', 'name' => 'B duplicate', 'latitude' => 47.4982, 'longitude' => 19.0403],
];

assert_same(1, count(pc_tour_plan([$venues[0]], $start, 1, 5000)), 'Single venue');
assert_same(2, count(pc_tour_plan($venues, $start, 2, 5000)), 'Duplicate venue removal');

$threwForDuplicateCount = false;
try {
  pc_tour_plan($venues, $start, 3, 5000);
} catch (DomainException $error) {
  $threwForDuplicateCount = true;
}
if (!$threwForDuplicateCount) {
  fwrite(STDERR, "Duplicate pubs must not count as separate stops" . PHP_EOL);
  exit(1);
}

$threwForNoVenues = false;
try {
  pc_tour_plan([], $start, 1, 5000);
} catch (DomainException $error) {
  $threwForNoVenues = true;
}
if (!$threwForNoVenues) {
  fwrite(STDERR, "An empty venue list must be reported" . PHP_EOL);
  exit(1);
}

$threwForInsufficientVenues = false;
try {
  pc_tour_plan([$venues[0]], $start, 2, 5000);
} catch (DomainException $error) {
  $threwForInsufficientVenues = true;
}
if (!$threwForInsufficientVenues) {
  fwrite(STDERR, "Insufficient venues must be reported" . PHP_EOL);
  exit(1);
}

echo "Tour planner tests passed" . PHP_EOL;
