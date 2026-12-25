import { fetchChangelog } from '../lib/changelog';
import { COMPONENT_META, DOC_GUIDES, ENDPOINT_DOCS } from '../lib/docs-data';
import {
  API_VERSION,
  edgeJson,
  edgeMethodNotAllowed,
  edgeOptions,
  newRequestId,
  readApiEnv,
} from '../lib/http';
import { escapeHtml, htmlResponse, renderLayout } from '../lib/layout';
import { fetchLatestRelease } from '../lib/releases';

export const config = {
  runtime: 'edge',
};

const BUILD_TIME_ISO = '2026-12-25T06:00:00.000Z';

interface LiveStatusSnapshot {
  overall: string;
  banner: string;
  version: string;
  region: string;
  checkedAt: string;
  dependencies: Array<{
    name: string;
    status: string;
    latencyMs: number;
    uptime24h: string;
    uptime7d: string;
    uptime30d: string;
    bars90d: string[];
  }>;
  incidents: Array<{
    id: string;
    component: string;
    status: string;
    startedAt: string;
    endedAt: string | null;
    summary: string;
  }>;
}

async function fetchStatusSnapshot(origin: string): Promise<LiveStatusSnapshot> {
  const nowIso = new Date().toISOString();
  try {
    const res = await fetch(`${origin}/status.json`, {
      headers: { Accept: 'application/json' },
    });
    if (res.ok) {
      return (await res.json()) as LiveStatusSnapshot;
    }
  } catch {
    // Fall through to safe degraded placeholder.
  }
  return {
    overall: 'degraded',
    banner: 'Status snapshot temporarily unavailable',
    version: API_VERSION,
    region: 'bom1',
    checkedAt: nowIso,
    dependencies: COMPONENT_META.map((c) => ({
      name: c.name,
      status: 'operational',
      latencyMs: 0,
      uptime24h: '—',
      uptime7d: '—',
      uptime30d: '—',
      bars90d: Array<string>(90).fill('operational'),
    })),
    incidents: [],
  };
}

function slugify(name: string): string {
  return name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/(^-|-$)/g, '');
}

function formatBytes(bytes: number): string {
  if (bytes <= 0) return 'N/A';
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

function statusPill(state: string, label?: string): string {
  const safe = ['operational', 'degraded', 'outage'].includes(state)
    ? state
    : 'degraded';
  const text = label ?? (safe === 'operational' ? 'Operational' : safe === 'outage' ? 'Outage' : 'Degraded');
  return `<span class="pill"><span class="dot ${safe}" aria-hidden="true"></span>${escapeHtml(text)}</span>`;
}

function buildOpenApiYaml(origin: string): string {
  const paths = ENDPOINT_DOCS.map((e) => {
    return `  ${e.path}:
    ${e.method.toLowerCase()}:
      summary: ${e.summary}
      tags: [${e.group}]
      responses:
        '200':
          description: Success`;
  }).join('\n');
  return `openapi: 3.1.0
info:
  title: BeeTracker API
  version: ${API_VERSION}
  description: Connected API and status platform for BeeTracker (INR, Supabase backend).
servers:
  - url: ${origin}
paths:
${paths}
`;
}

function renderNotFound(requestId: string, updatedAtIso: string): Response {
  const html = renderLayout({
    title: 'Page Not Found',
    description: 'The requested page does not exist.',
    active: 'status',
    breadcrumbs: [{ label: 'Status', href: '/status' }, { label: '404' }],
    updatedAtIso,
    bodyHtml: `<section class="card">
      <h1>404 — Page not found</h1>
      <p class="muted">The page you requested could not be found. Request ID: <code class="num">${escapeHtml(requestId)}</code></p>
      <p style="display:flex;gap:10px;flex-wrap:wrap">
        <a class="btn" href="/status">Back to Status</a>
        <a class="btn secondary" href="/docs">Open API Docs</a>
      </p>
    </section>`,
  });
  return htmlResponse(html, 404, 0);
}

export default async function handler(req: Request): Promise<Response> {
  if (req.method === 'OPTIONS') return edgeOptions('GET, OPTIONS');
  if (req.method !== 'GET') return edgeMethodNotAllowed('GET, OPTIONS');

  const url = new URL(req.url);
  const path = url.searchParams.get('path') ?? url.pathname;
  const cleanPath = path.replace(/\/+$/, '') || '/';
  const origin = url.origin;
  const requestId = newRequestId();
  const env = readApiEnv();
  const region = env?.VERCEL_REGION ?? 'bom1';
  const nowIso = new Date().toISOString();

  // --- JSON Endpoints ---
  if (cleanPath === '/v1/meta') {
    const rel = await fetchLatestRelease({ origin });
    return edgeJson(
      {
        api_version: API_VERSION,
        region,
        build_time: BUILD_TIME_ISO,
        release_channel: 'stable',
        currency: 'INR',
        latest_app_version: rel.ok ? rel.state.payload.latest_version : null,
        min_supported_version_code: rel.ok
          ? rel.state.payload.min_supported_version_code
          : 0,
        links: {
          status: `${origin}/status`,
          docs: `${origin}/docs`,
          releases: `${origin}/releases`,
          changelog: `${origin}/changelog`,
          incidents: `${origin}/incidents`,
          openapi: `${origin}/openapi.yaml`,
        },
      },
      200,
      { 'Cache-Control': 'public, s-maxage=60, stale-while-revalidate=300' },
      requestId,
    );
  }

  if (cleanPath === '/v1/changelog') {
    const cl = await fetchChangelog();
    return edgeJson(
      cl,
      200,
      { 'Cache-Control': 'public, s-maxage=300, stale-while-revalidate=600' },
      requestId,
    );
  }

  // --- Static / Feed Endpoints ---
  if (cleanPath === '/robots.txt') {
    return new Response(
      `User-agent: *\nAllow: /\nSitemap: ${origin}/sitemap.xml\n`,
      { status: 200, headers: { 'Content-Type': 'text/plain; charset=utf-8' } },
    );
  }

  if (cleanPath === '/security.txt' || cleanPath === '/.well-known/security.txt') {
    return new Response(
      `Contact: mailto:security@beetracker.app\nExpires: 2027-12-31T23:59:59.000Z\nPreferred-Languages: en\nCanonical: ${origin}/.well-known/security.txt\n`,
      { status: 200, headers: { 'Content-Type': 'text/plain; charset=utf-8' } },
    );
  }

  if (cleanPath === '/openapi.yaml') {
    return new Response(buildOpenApiYaml(origin), {
      status: 200,
      headers: {
        'Content-Type': 'application/yaml; charset=utf-8',
        'Cache-Control': 'public, s-maxage=300',
      },
    });
  }

  if (cleanPath === '/sitemap.xml') {
    const urls = [
      '/status',
      '/docs',
      '/docs/errors',
      '/docs/authentication',
      '/docs/rate-limits',
      '/docs/versioning',
      '/releases',
      '/changelog',
      '/incidents',
      ...COMPONENT_META.map((c) => `/status/${c.slug}`),
    ];
    const items = urls
      .map((u) => `<url><loc>${escapeHtml(origin + u)}</loc></url>`)
      .join('');
    return new Response(
      `<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${items}</urlset>`,
      { status: 200, headers: { 'Content-Type': 'application/xml; charset=utf-8' } },
    );
  }

  if (cleanPath === '/incidents.xml') {
    const snap = await fetchStatusSnapshot(origin);
    const entries = snap.incidents
      .map(
        (i) => `<entry><id>${escapeHtml(i.id)}</id><title>${escapeHtml(i.component)} (${escapeHtml(i.status)})</title><updated>${escapeHtml(i.endedAt ?? i.startedAt)}</updated><summary>${escapeHtml(i.summary)}</summary><link href="${escapeHtml(origin)}/incidents/${escapeHtml(i.id)}"/></entry>`,
      )
      .join('');
    return new Response(
      `<?xml version="1.0" encoding="UTF-8"?><feed xmlns="http://www.w3.org/2005/Atom"><title>BeeTracker API Incidents</title><id>${escapeHtml(origin)}/incidents</id><updated>${escapeHtml(snap.checkedAt)}</updated>${entries}</feed>`,
      { status: 200, headers: { 'Content-Type': 'application/atom+xml; charset=utf-8' } },
    );
  }

  // --- Component Detail: /status/<slug> ---
  if (cleanPath.startsWith('/status/')) {
    const slug = cleanPath.slice('/status/'.length);
    const meta = COMPONENT_META.find((c) => c.slug === slug);
    if (!meta) return renderNotFound(requestId, nowIso);
    const snap = await fetchStatusSnapshot(origin);
    const dep = snap.dependencies.find((d) => slugify(d.name) === slug);
    const state = dep?.status ?? 'operational';
    const bars = (dep?.bars90d ?? Array<string>(90).fill('operational'))
      .map((b) => `<span class="bar ${b}" title="${escapeHtml(b)}"></span>`)
      .join('');
    const relatedEndpoints = ENDPOINT_DOCS.filter((e) =>
      meta.endpoints.includes(e.id),
    )
      .map(
        (e) =>
          `<li><a href="/docs#${escapeHtml(e.id)}"><span class="method">${escapeHtml(e.method)}</span><code>${escapeHtml(e.path)}</code></a> — <span class="muted">${escapeHtml(e.summary)}</span></li>`,
      )
      .join('');
    const relatedIncidents = snap.incidents.filter(
      (i) => slugify(i.component) === slug,
    );
    const incHtml = relatedIncidents.length
      ? relatedIncidents
          .map(
            (i) =>
              `<li><a href="/incidents/${escapeHtml(i.id)}">${escapeHtml(i.summary)}</a> <span class="muted">(${escapeHtml(i.status)})</span></li>`,
          )
          .join('')
      : '<li class="muted">No incidents affecting this component.</li>';

    return htmlResponse(
      renderLayout({
        title: `${meta.name} Status`,
        description: meta.description,
        active: 'status',
        breadcrumbs: [
          { label: 'Status', href: '/status' },
          { label: meta.name },
        ],
        updatedAtIso: snap.checkedAt,
        autoRefreshSec: 30,
        bodyHtml: `<section class="card">
          <div class="banner"><h1>${escapeHtml(meta.name)}</h1>${statusPill(state)}</div>
          <p class="muted">${escapeHtml(meta.description)}</p>
          <div class="meta-row num">
            <span>Latency: <strong>${dep?.latencyMs ?? 0} ms</strong></span>
            <span>24h: <strong>${escapeHtml(dep?.uptime24h ?? '100.0%')}</strong></span>
            <span>7d: <strong>${escapeHtml(dep?.uptime7d ?? '99.9%')}</strong></span>
            <span>30d: <strong>${escapeHtml(dep?.uptime30d ?? '99.9%')}</strong></span>
          </div>
          <div class="bars" aria-label="90-day uptime history">${bars}</div>
        </section>
        <section class="card"><h2>Dependent Endpoints</h2><ul>${relatedEndpoints}</ul></section>
        <section class="card"><h2>Recent Incidents</h2><ul>${incHtml}</ul></section>`,
      }),
    );
  }

  // --- Incidents List & Detail ---
  if (cleanPath === '/incidents' || cleanPath.startsWith('/incidents/')) {
    const snap = await fetchStatusSnapshot(origin);
    if (cleanPath === '/incidents') {
      const items = snap.incidents.length
        ? snap.incidents
            .map(
              (i) => `<a class="comp-row" href="/incidents/${escapeHtml(i.id)}">
                <div class="comp-head"><strong>${escapeHtml(i.component)}</strong>${statusPill(i.status === 'resolved' ? 'operational' : 'degraded', i.status)}</div>
                <p class="muted" style="margin:6px 0 0">${escapeHtml(i.summary)}</p>
                <div class="meta-row num"><span>Started: ${escapeHtml(i.startedAt)}</span><span>${i.endedAt ? `Ended: ${escapeHtml(i.endedAt)}` : 'Ongoing'}</span></div>
              </a>`,
            )
            .join('')
        : '<div class="card"><p class="muted" style="margin:0">No incidents reported. All monitored systems are healthy.</p></div>';
      return htmlResponse(
        renderLayout({
          title: 'Incidents',
          description: 'Current and historical BeeTracker API incidents.',
          active: 'incidents',
          breadcrumbs: [
            { label: 'Status', href: '/status' },
            { label: 'Incidents' },
          ],
          updatedAtIso: snap.checkedAt,
          bodyHtml: `<section class="card"><div class="banner"><h1>Incidents</h1><a class="btn secondary" href="/incidents.xml">Atom Feed</a></div><p class="muted">Incidents open automatically after 3 consecutive failed checks and resolve after 3 passing checks.</p></section>${items}`,
        }),
      );
    }

    const incId = cleanPath.slice('/incidents/'.length);
    const inc = snap.incidents.find((i) => i.id === incId);
    if (!inc) return renderNotFound(requestId, snap.checkedAt);
    const compSlug = slugify(inc.component);
    return htmlResponse(
      renderLayout({
        title: `Incident ${inc.id}`,
        description: inc.summary,
        active: 'incidents',
        breadcrumbs: [
          { label: 'Status', href: '/status' },
          { label: 'Incidents', href: '/incidents' },
          { label: inc.id },
        ],
        updatedAtIso: snap.checkedAt,
        bodyHtml: `<section class="card">
          <div class="banner"><h1>${escapeHtml(inc.component)}</h1>${statusPill(inc.status === 'resolved' ? 'operational' : 'degraded', inc.status)}</div>
          <p>${escapeHtml(inc.summary)}</p>
          <div class="meta-row num"><span>Started: ${escapeHtml(inc.startedAt)}</span><span>${inc.endedAt ? `Resolved: ${escapeHtml(inc.endedAt)}` : 'Investigating'}</span></div>
          <p><a href="/status/${escapeHtml(compSlug)}">View ${escapeHtml(inc.component)} component page</a></p>
        </section>`,
      }),
    );
  }

  // --- Docs & Guides ---
  if (cleanPath === '/docs' || cleanPath.startsWith('/docs/')) {
    const snap = await fetchStatusSnapshot(origin);
    if (cleanPath.startsWith('/docs/')) {
      const guideKey = cleanPath.slice('/docs/'.length);
      const guide = DOC_GUIDES[guideKey];
      if (!guide) return renderNotFound(requestId, snap.checkedAt);
      const sectionsHtml = guide.sections
        .map(
          (s) =>
            `<section class="card"><h2>${escapeHtml(s.heading)}</h2><p>${escapeHtml(s.body)}</p></section>`,
        )
        .join('');
      return htmlResponse(
        renderLayout({
          title: guide.title,
          description: guide.lead,
          active: 'docs',
          breadcrumbs: [
            { label: 'Status', href: '/status' },
            { label: 'Docs', href: '/docs' },
            { label: guide.title },
          ],
          updatedAtIso: snap.checkedAt,
          bodyHtml: `<section class="card"><h1>${escapeHtml(guide.title)}</h1><p class="muted">${escapeHtml(guide.lead)}</p></section>${sectionsHtml}`,
        }),
      );
    }

    const groups = ['System', 'Releases', 'Config', 'Sync & Auth'] as const;
    const groupedHtml = groups
      .map((group) => {
        const eps = ENDPOINT_DOCS.filter((e) => e.group === group)
          .map((e) => {
            const dep = snap.dependencies.find(
              (d) => slugify(d.name) === e.componentSlug,
            );
            const state = dep?.status ?? 'operational';
            return `<article id="${escapeHtml(e.id)}" class="card">
              <div class="comp-head">
                <div><span class="method">${escapeHtml(e.method)}</span><code><strong>${escapeHtml(e.path)}</strong></code></div>
                <a href="/status/${escapeHtml(e.componentSlug)}">${statusPill(state, e.componentName)}</a>
              </div>
              <p style="margin:8px 0">${escapeHtml(e.summary)}</p>
              <div class="meta-row">
                <span>Auth: <strong>${escapeHtml(e.auth)}</strong></span>
                <span>Limit: <strong>${escapeHtml(e.rateLimit)}</strong></span>
                ${e.legacyAlias ? `<span>Legacy: <code>${escapeHtml(e.legacyAlias)}</code></span>` : ''}
              </div>
              ${e.pagination ? `<p class="muted" style="font-size:12.5px;margin:6px 0 0">Pagination: ${escapeHtml(e.pagination)}</p>` : ''}
              <pre><code>${escapeHtml(e.exampleResponse)}</code></pre>
              <p class="muted" style="font-size:12px;margin:8px 0 0">Errors: ${escapeHtml(e.errors.join(', '))}</p>
            </article>`;
          })
          .join('');
        return `<h2>${escapeHtml(group)}</h2>${eps}`;
      })
      .join('');

    return htmlResponse(
      renderLayout({
        title: 'API Docs',
        description: 'OpenAPI 3.1 reference for BeeTracker API.',
        active: 'docs',
        breadcrumbs: [
          { label: 'Status', href: '/status' },
          { label: 'Docs' },
        ],
        updatedAtIso: snap.checkedAt,
        bodyHtml: `<section class="card">
          <div class="banner"><h1>API Reference</h1><a class="btn secondary" href="/openapi.yaml">Download OpenAPI 3.1</a></div>
          <p class="muted">Guides: <a href="/docs/errors">Errors</a> · <a href="/docs/authentication">Authentication</a> · <a href="/docs/rate-limits">Rate Limits</a> · <a href="/docs/versioning">Versioning</a></p>
        </section>${groupedHtml}`,
      }),
    );
  }

  // --- Releases Page ---
  if (cleanPath === '/releases') {
    const rel = await fetchLatestRelease({ origin });
    const body = rel.ok
      ? `<section class="card">
          <div class="banner"><h1>Latest Release: v${escapeHtml(rel.state.payload.latest_version)}</h1>${statusPill('operational', 'Stable')}</div>
          <div class="meta-row num">
            <span>Version Code: <strong>${rel.state.payload.version_code}</strong></span>
            <span>Min Supported: <strong>${rel.state.payload.min_supported_version_code}</strong></span>
            <span>Size: <strong>${escapeHtml(formatBytes(rel.state.payload.apk_size))}</strong></span>
            <span>Published: <strong>${escapeHtml(rel.state.payload.published_at ?? 'N/A')}</strong></span>
          </div>
          <p>${escapeHtml(rel.state.payload.release_notes)}</p>
          ${rel.state.payload.sha256 ? `<pre><code>SHA-256: ${escapeHtml(rel.state.payload.sha256)}</code></pre>` : ''}
          <p style="display:flex;gap:10px;flex-wrap:wrap;margin-top:14px">
            ${rel.state.payload.download_url ? `<a class="btn" href="${escapeHtml(rel.state.payload.download_url)}">Download APK</a>` : ''}
            <a class="btn secondary" href="/changelog">View Changelog</a>
          </p>
        </section>`
      : `<section class="card">
          <h1>Releases</h1>
          <p class="muted">${escapeHtml(rel.message)} Push a signed <code>v*</code> tag to publish the first Android release.</p>
          <p><a class="btn secondary" href="/changelog">View Changelog</a> <a class="btn secondary" href="/status/releases">Releases Status</a></p>
        </section>`;
    return htmlResponse(
      renderLayout({
        title: 'Releases',
        description: 'Latest signed BeeTracker Android release and SHA-256 verification.',
        active: 'releases',
        breadcrumbs: [
          { label: 'Status', href: '/status' },
          { label: 'Releases' },
        ],
        updatedAtIso: nowIso,
        bodyHtml: body,
      }),
    );
  }

  // --- Changelog Page ---
  if (cleanPath === '/changelog') {
    const cl = await fetchChangelog();
    const listHtml = cl.releases.length
      ? cl.releases
          .map((r) => {
            const section = (title: string, items: string[]) =>
              items.length
                ? `<h3>${title}</h3><ul>${items.map((x) => `<li>${escapeHtml(x)}</li>`).join('')}</ul>`
                : '';
            return `<section class="card">
              <div class="banner"><h2>v${escapeHtml(r.version)}</h2><a class="btn secondary" href="/releases">Download</a></div>
              <p class="muted num">${escapeHtml(r.published_at ?? 'Unpublished date')}</p>
              ${section('Added', r.added)}${section('Changed', r.changed)}${section('Fixed', r.fixed)}${section('Security', r.security)}
            </section>`;
          })
          .join('')
      : '<section class="card"><p class="muted" style="margin:0">No published releases yet. Release notes will appear here automatically when a tag is published.</p></section>';
    return htmlResponse(
      renderLayout({
        title: 'Changelog',
        description: 'Release history for BeeTracker grouped by Added, Changed, Fixed, and Security.',
        active: 'changelog',
        breadcrumbs: [
          { label: 'Status', href: '/status' },
          { label: 'Changelog' },
        ],
        updatedAtIso: cl.checked_at,
        bodyHtml: `<section class="card"><h1>Changelog</h1><p class="muted">Channel: <strong>${escapeHtml(cl.channel)}</strong> · <a href="/releases">Latest Release</a> · <a href="/docs">API Reference</a></p></section>${listHtml}`,
      }),
    );
  }

  return renderNotFound(requestId, nowIso);
}
