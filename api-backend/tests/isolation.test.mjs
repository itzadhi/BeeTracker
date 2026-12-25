import assert from 'node:assert/strict';
import { test } from 'node:test';

const API_BASE = process.env.API_BASE_URL || 'https://beetracker-api.vercel.app';

test('isolation: /v1/sync/status rejects unauthenticated requests with 401', async () => {
  const res = await fetch(`${API_BASE}/v1/sync/status`);
  assert.equal(res.status, 401);
  const body = await res.json();
  assert.equal(body.error?.code, 'UNAUTHORIZED');
});

test('isolation: /v1/sync/status rejects tampered bearer token with 401', async () => {
  const res = await fetch(`${API_BASE}/v1/sync/status`, {
    headers: { Authorization: 'Bearer tampered.invalid.jwt' },
  });
  assert.equal(res.status, 401);
});

test('isolation: /v1/auth/delete-account rejects unauthenticated requests with 401', async () => {
  const res = await fetch(`${API_BASE}/v1/auth/delete-account`, {
    method: 'POST',
  });
  assert.equal(res.status, 401);
});

test('isolation: /v1/auth/delete-account rejects tampered token with 401', async () => {
  const res = await fetch(`${API_BASE}/v1/auth/delete-account`, {
    method: 'POST',
    headers: { Authorization: 'Bearer forged.user.token' },
  });
  assert.equal(res.status, 401);
});

test('isolation: /v1/config exposes no service role key or GitHub token', async () => {
  const res = await fetch(`${API_BASE}/v1/config`);
  assert.equal(res.status, 200);
  const text = await res.text();
  assert.doesNotMatch(text, /service_role/i);
  assert.doesNotMatch(text, /github_pat_/i);
  assert.doesNotMatch(text, /GITHUB_TOKEN/i);
});

test('isolation: /status.json exposes no secrets, stack traces, or user data', async () => {
  const res = await fetch(`${API_BASE}/status.json`);
  assert.equal(res.status, 200);
  const text = await res.text();
  assert.doesNotMatch(text, /service_role/i);
  assert.doesNotMatch(text, /github_pat_/i);
  assert.doesNotMatch(text, /@gmail\.com/i);
  assert.doesNotMatch(text, /at\s+\w+\s+\(/);
});
