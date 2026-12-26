import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  checkReleaseRateLimit,
  fetchLatestRelease,
  readReleaseEnv,
  resetReleaseCacheForTests,
} from '../lib/releases.ts';

const VALID_ENV = {
  GITHUB_TOKEN: 'ghp_test_placeholder_token_value',
  GITHUB_REPO: 'itzadhi/BeeTracker',
  GITHUB_RELEASE_CHANNEL: 'stable',
  GITHUB_REPO_PRIVATE: true,
};

const SAMPLE_RELEASE = [
  {
    tag_name: 'v1.2.0',
    name: 'BeeTracker 1.2.0',
    body: 'Initial release notes',
    draft: false,
    prerelease: false,
    published_at: '2026-12-20T00:00:00Z',
    assets: [
      {
        id: 101,
        name: 'app-arm64-v8a-prod-release.apk',
        size: 19900000,
        browser_download_url:
          'https://github.com/itzadhi/BeeTracker/releases/download/v1.2.0/app-arm64-v8a-prod-release.apk',
      },
      {
        id: 102,
        name: 'update.json',
        size: 256,
        browser_download_url:
          'https://github.com/itzadhi/BeeTracker/releases/download/v1.2.0/update.json',
      },
    ],
  },
];

const SAMPLE_MANIFEST = {
  version: '1.2.0',
  version_code: 120,
  min_supported_version_code: 100,
  mandatory: true,
  release_notes: 'Security update and faster sync.',
  sha256: 'a'.repeat(64),
};

test('readReleaseEnv fails cleanly when token is missing', () => {
  const res = readReleaseEnv({ GITHUB_REPO: 'itzadhi/BeeTracker' });
  assert.equal(res.ok, false);
  if (!res.ok) {
    assert.match(res.error, /GITHUB_TOKEN/i);
  }
});

test('fetchLatestRelease succeeds for private repo and hides GitHub asset URL', async () => {
  resetReleaseCacheForTests();
  const mockFetch = async (url) => {
    if (String(url).includes('/releases?')) {
      return new Response(JSON.stringify(SAMPLE_RELEASE), {
        status: 200,
        headers: { etag: '"etag-1"' },
      });
    }
    return new Response(JSON.stringify(SAMPLE_MANIFEST), { status: 200 });
  };

  const res = await fetchLatestRelease({
    origin: 'https://beetracker-api.vercel.app',
    env: VALID_ENV,
    fetchImpl: mockFetch,
    now: 1_000,
  });

  assert.equal(res.ok, true);
  if (res.ok) {
    assert.equal(res.state.payload.latest_version, '1.2.0');
    assert.equal(res.state.payload.version_code, 120);
    assert.equal(res.state.payload.min_supported_version_code, 100);
    assert.equal(res.state.payload.mandatory, true);
    assert.equal(res.state.payload.sha256, 'a'.repeat(64));
    assert.equal(
      res.state.payload.download_url,
      'https://beetracker-api.vercel.app/v1/app/download?tag=v1.2.0',
    );
  }
});

test('fetchLatestRelease serves stale cache when GitHub is down', async () => {
  resetReleaseCacheForTests();
  const okFetch = async (url) => {
    if (String(url).includes('/releases?')) {
      return new Response(JSON.stringify(SAMPLE_RELEASE), { status: 200 });
    }
    return new Response(JSON.stringify(SAMPLE_MANIFEST), { status: 200 });
  };
  await fetchLatestRelease({
    origin: 'https://beetracker-api.vercel.app',
    env: VALID_ENV,
    fetchImpl: okFetch,
    now: 1_000,
  });

  const downFetch = async () => new Response('down', { status: 503 });
  const staleRes = await fetchLatestRelease({
    origin: 'https://beetracker-api.vercel.app',
    env: VALID_ENV,
    fetchImpl: downFetch,
    now: 1_000 + 6 * 60 * 1000,
  });

  assert.equal(staleRes.ok, true);
  if (staleRes.ok) {
    assert.equal(staleRes.stale, true);
    assert.equal(staleRes.state.payload.version_code, 120);
  }
});

test('fetchLatestRelease returns 404 when only draft/prerelease exist on stable', async () => {
  resetReleaseCacheForTests();
  const mockFetch = async () =>
    new Response(
      JSON.stringify([{ ...SAMPLE_RELEASE[0], prerelease: true }]),
      { status: 200 },
    );
  const res = await fetchLatestRelease({
    origin: 'https://beetracker-api.vercel.app',
    env: VALID_ENV,
    fetchImpl: mockFetch,
    now: 1_000,
  });
  assert.equal(res.ok, false);
  if (!res.ok) assert.equal(res.status, 404);
});

test('fetchLatestRelease returns 502 on malformed release payload', async () => {
  resetReleaseCacheForTests();
  const mockFetch = async () =>
    new Response(JSON.stringify({ not: 'an array' }), { status: 200 });
  const res = await fetchLatestRelease({
    origin: 'https://beetracker-api.vercel.app',
    env: VALID_ENV,
    fetchImpl: mockFetch,
    now: 1_000,
  });
  assert.equal(res.ok, false);
  if (!res.ok) assert.equal(res.status, 502);
});

test('checkReleaseRateLimit enforces 60 req/min per IP', () => {
  resetReleaseCacheForTests();
  for (let i = 0; i < 60; i += 1) {
    assert.equal(checkReleaseRateLimit('1.2.3.4', 1000).limited, false);
  }
  const over = checkReleaseRateLimit('1.2.3.4', 1000);
  assert.equal(over.limited, true);
  assert.ok(over.retryAfterSec >= 1);
});
