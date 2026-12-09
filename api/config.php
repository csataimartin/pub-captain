<?php
header('Content-Type: application/json; charset=utf-8');
header('X-Powered-By: PubCaptain/1.0');
header('Cache-Control: no-store');

const PUBCAPTAIN_USER_AGENT = 'PubCaptain/1.0';
const PUBCAPTAIN_CACHE_DIR = __DIR__ . '/cache';
const PUBCAPTAIN_CITY_TTL = 86400;
const PUBCAPTAIN_VENUE_TTL = 600;

function pc_send_json(int $status, array $data): never {
  http_response_code($status);
  echo json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
  exit;
}

function pc_clean_param(string $key, int $maxLength = 200): string {
  $value = $_GET[$key] ?? '';
  return trim(mb_substr((string) $value, 0, $maxLength));
}

function pc_cache_path(string $namespace, array $parts): string {
  $key = hash('sha256', json_encode($parts));
  return PUBCAPTAIN_CACHE_DIR . '/' . $namespace . '-' . $key . '.json';
}

function pc_cache_read(string $namespace, array $parts, int $ttl): ?array {
  $path = pc_cache_path($namespace, $parts);
  if (!is_file($path) || (time() - filemtime($path)) > $ttl) return null;
  $raw = @file_get_contents($path);
  if ($raw === false) return null;
  $data = json_decode($raw, true);
  return is_array($data) ? $data : null;
}

function pc_cache_write(string $namespace, array $parts, array $data): void {
  if (!is_dir(PUBCAPTAIN_CACHE_DIR)) @mkdir(PUBCAPTAIN_CACHE_DIR, 0755, true);
  $path = pc_cache_path($namespace, $parts);
  $tmp = $path . '.tmp-' . getmypid();
  @file_put_contents($tmp, json_encode($data, JSON_UNESCAPED_UNICODE), LOCK_EX);
  @rename($tmp, $path);
}

function pc_http_get(string $url, array $headers = []): ?array {
  $headers[] = 'User-Agent: ' . PUBCAPTAIN_USER_AGENT;
  $headers[] = 'Accept: application/json';
  $ch = curl_init($url);
  curl_setopt_array($ch, [
    CURLOPT_RETURNTRANSFER => true,
    CURLOPT_FOLLOWLOCATION => true,
    CURLOPT_CONNECTTIMEOUT => 8,
    CURLOPT_TIMEOUT => 20,
    CURLOPT_HTTPHEADER => $headers,
  ]);
  $body = curl_exec($ch);
  $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
  curl_close($ch);
  if ($body === false || $status < 200 || $status >= 300) return null;
  $json = json_decode((string) $body, true);
  return is_array($json) ? $json : null;
}

function pc_http_post(string $url, array $form, int $timeout = 20): ?array {
  $ch = curl_init($url);
  curl_setopt_array($ch, [
    CURLOPT_RETURNTRANSFER => true,
    CURLOPT_POST => true,
    CURLOPT_POSTFIELDS => http_build_query($form),
    CURLOPT_CONNECTTIMEOUT => 8,
    CURLOPT_TIMEOUT => $timeout,
    CURLOPT_HTTPHEADER => [
      'User-Agent: ' . PUBCAPTAIN_USER_AGENT,
      'Accept: application/json',
      'Content-Type: application/x-www-form-urlencoded',
    ],
  ]);
  $body = curl_exec($ch);
  $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
  curl_close($ch);
  if ($body === false || $status < 200 || $status >= 300) return null;
  $json = json_decode((string) $body, true);
  return is_array($json) ? $json : null;
}

function pc_client_ip(): string {
  $raw = $_SERVER['HTTP_CF_CONNECTING_IP'] ?? ($_SERVER['REMOTE_ADDR'] ?? 'unknown');
  return substr(preg_replace('/[^a-fA-F0-9:.]/', '', (string) $raw), 0, 45);
}

function pc_rate_limit(string $namespace, int $limit, int $windowSeconds): bool {
  $dir = PUBCAPTAIN_CACHE_DIR . '/ratelimit';
  if (!is_dir($dir)) @mkdir($dir, 0755, true);
  $path = $dir . '/' . $namespace . '-' . hash('sha256', pc_client_ip()) . '.json';
  $now = time();
  $bucket = is_file($path) ? (json_decode((string) @file_get_contents($path), true) ?: []) : [];
  if (($bucket['start'] ?? 0) + $windowSeconds <= $now) $bucket = ['start' => $now, 'count' => 0];
  $bucket['count'] = (int) ($bucket['count'] ?? 0) + 1;
  @file_put_contents($path, json_encode($bucket), LOCK_EX);
  return $bucket['count'] <= $limit;
}
