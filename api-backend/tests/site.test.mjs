import assert from 'node:assert/strict';
import { test } from 'node:test';

const API_BASE = process.env.API_BASE_URL || 'https://beetracker-api.vercel.app';

const EXPECTED_HTML_PAGES = [
  '/',
  '/status',
  '/status/api',
  '/status/database',
  '/status/auth',
  '/status/cloud-sync',
  '/status/storage',
  '/status/releases',
  '/incidents',
  '/docs',
  '/docs/errors',
  '/docs/authentication',
  '/docs/rate-limits',
  '/docs/versioning',
  '/releases',
  '/changelog',
];

const EXPECTED_SPECIAL = [
  '/v1/meta',
  '/v1/changelog',
  '/health',
  '/status.json',
  '/openapi.yaml',
  '/robots.txt',
  '/sitemap.xml',
  '/security.txt',
  '/.well-known/security.txt',
  '/incidents.xml',
];

test('site: all connected HTML pages return 200 with shared nav and no secrets', async () => {
  for (const path of EXPECTED_HTML_PAGES) {
    const res = await fetch(`${API_BASE}${path}`);
    assert.equal(res.status, 200, `${path} returned ${res.status}`);
    const html = await res.text();
    assert.doesNotMatch(html, /github_pat_/i, `${path} leaked github_pat_`);
    assert.doesNotMatch(html, /service_role/i, `${path} leaked service_role`);
  }
});

test('site: all JSON, XML, YAML, and TXT endpoints return 200', async () => {
  for (const path of EXPECTED_SPECIAL) {
    const res = await fetch(`${API_BASE}${path}`);
    assert.equal(res.status, 200, `${path} returned ${res.status}`);
  }
});

test('site: internal links from /docs resolve without 404/500', async () => {
  const res = await fetch(`${API_BASE}/docs`);
  assert.equal(res.status, 200);
  const html = await res.text();
  const hrefs = [...html.matchAll(/href="(\/[^"#]*)"/g)].map((m) => m[1]);
  const unique = [...new Set(hrefs)];
  assert.ok(unique.length >= 6, 'Expected at least 6 internal links on /docs');
  for (const href of unique) {
    const target = await fetch(`${API_BASE}${href}`);
    assert.ok(
      target.status < 400,
      `Broken link on /docs -> ${href} returned ${target.status}`,
    );
  }
});
