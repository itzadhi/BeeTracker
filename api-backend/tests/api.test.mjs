import test from 'node:test';
import assert from 'node:assert/strict';

const BASE = process.env.API_TEST_BASE_URL || 'https://beetracker-api.vercel.app';

test('GET /v1/health returns 200 ok JSON', async () => {
  const res = await fetch(`${BASE}/v1/health`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.status, 'ok');
  assert.ok(res.headers.get('x-request-id'));
});

test('GET /api/health emits legacy deprecation headers', async () => {
  const res = await fetch(`${BASE}/api/health`);
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('deprecation'), 'true');
  assert.match(res.headers.get('link') ?? '', /<\/v1\/health>; rel="successor-version"/);
});

test('GET /status.json returns detailed dependency telemetry', async () => {
  const res = await fetch(`${BASE}/status.json`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.ok(['operational', 'degraded', 'outage'].includes(body.overall));
  assert.equal(body.dependencies.length, 6);
  assert.ok(Array.isArray(body.incidents));
  assert.ok(Array.isArray(body.sparklineMs));
});

test('GET /v1/config returns INR config', async () => {
  const res = await fetch(`${BASE}/v1/config`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.defaultCurrency, 'INR');
  assert.ok(body.supabaseUrl.startsWith('https://'));
});

test('GET /v1/sync/status rejects invalid pagination with 400', async () => {
  const res = await fetch(`${BASE}/v1/sync/status?limit=999`);
  assert.equal(res.status, 400);
  const body = await res.json();
  assert.equal(body.error.code, 'VALIDATION_ERROR');
});

test('GET /v1/sync/status rejects missing token with 401', async () => {
  const res = await fetch(`${BASE}/v1/sync/status`);
  assert.equal(res.status, 401);
  const body = await res.json();
  assert.equal(body.error.code, 'UNAUTHORIZED');
});

test('POST /v1/auth/delete-account rejects invalid token with 401', async () => {
  const res = await fetch(`${BASE}/v1/auth/delete-account`, {
    method: 'POST',
    headers: { Authorization: 'Bearer invalid_token_1234567890' },
  });
  assert.equal(res.status, 401);
  const body = await res.json();
  assert.equal(body.error.code, 'UNAUTHORIZED');
});

test('POST /v1/health rejects invalid HTTP method with 405', async () => {
  const res = await fetch(`${BASE}/v1/health`, { method: 'POST' });
  assert.equal(res.status, 405);
  const body = await res.json();
  assert.equal(body.error.code, 'METHOD_NOT_ALLOWED');
});
