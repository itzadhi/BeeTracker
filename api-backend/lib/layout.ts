export function escapeHtml(raw: string): string {
  return raw
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

export type NavKey = 'status' | 'docs' | 'releases' | 'changelog' | 'incidents' | 'health';

const NAV_ITEMS: Array<{ key: NavKey; label: string; href: string }> = [
  { key: 'status', label: 'Status', href: '/status' },
  { key: 'docs', label: 'Docs', href: '/docs' },
  { key: 'releases', label: 'Releases', href: '/releases' },
  { key: 'changelog', label: 'Changelog', href: '/changelog' },
  { key: 'incidents', label: 'Incidents', href: '/incidents' },
  { key: 'health', label: 'Health', href: '/health' },
];

const FAVICON_SVG = encodeURIComponent(
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><rect width="32" height="32" rx="8" fill="#0B0B0B"/><circle cx="16" cy="16" r="7" fill="#3DDC3D"/></svg>',
);

const SHARED_CSS = `
:root {
  color-scheme: dark light;
  --bg: #0B0B0B;
  --card: #161616;
  --raised: #1C1C1C;
  --border: #262626;
  --text: #FFFFFF;
  --muted: #9A9A9A;
  --accent: #3DDC3D;
  --warn: #F5B942;
  --down: #F25555;
}
@media (prefers-color-scheme: light) {
  :root {
    --bg: #F6F7F8;
    --card: #FFFFFF;
    --raised: #EEF0F2;
    --border: #DFE3E8;
    --text: #111315;
    --muted: #5A6068;
    --accent: #1B8F1B;
    --warn: #A86A00;
    --down: #C92A2A;
  }
}
* { box-sizing: border-box; }
html, body { margin: 0; padding: 0; background: var(--bg); color: var(--text); font-family: ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; line-height: 1.5; }
a { color: var(--accent); text-decoration: none; }
a:hover, a:focus-visible { text-decoration: underline; }
a:focus-visible, button:focus-visible, input:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
.wrap { max-width: 960px; margin: 0 auto; padding: 20px 16px 48px; }
header { border-bottom: 1px solid var(--border); background: var(--card); position: sticky; top: 0; z-index: 10; }
.header-inner { max-width: 960px; margin: 0 auto; padding: 12px 16px; display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 12px; }
.brand { display: inline-flex; align-items: center; gap: 8px; font-weight: 700; color: var(--text); font-size: 16px; }
.brand-dot { width: 10px; height: 10px; border-radius: 999px; background: var(--accent); display: inline-block; }
nav { display: flex; flex-wrap: wrap; gap: 6px; }
nav a { color: var(--muted); font-size: 13.5px; padding: 6px 10px; border-radius: 8px; }
nav a[aria-current="page"] { color: var(--text); background: var(--raised); font-weight: 600; }
.crumbs { font-size: 12.5px; color: var(--muted); margin-bottom: 14px; display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }
.card { background: var(--card); border: 1px solid var(--border); border-radius: 14px; padding: 18px; margin-bottom: 14px; }
.banner { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 12px; }
.banner h1 { margin: 0; font-size: 24px; letter-spacing: -0.02em; }
.pill { display: inline-flex; align-items: center; gap: 7px; font-size: 12.5px; font-weight: 600; padding: 4px 10px; border-radius: 999px; background: var(--raised); border: 1px solid var(--border); }
.dot { width: 8px; height: 8px; border-radius: 999px; display: inline-block; flex-shrink: 0; }
.dot.operational { background: var(--accent); }
.dot.degraded { background: var(--warn); }
.dot.outage { background: var(--down); }
.muted { color: var(--muted); }
.num { font-variant-numeric: tabular-nums; }
.grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 12px; }
.comp-row { display: block; padding: 14px 16px; border: 1px solid var(--border); border-radius: 12px; background: var(--card); color: var(--text); margin-bottom: 10px; }
.comp-row:hover { border-color: var(--accent); text-decoration: none; }
.comp-head { display: flex; justify-content: space-between; align-items: center; gap: 10px; flex-wrap: wrap; }
.bars { display: flex; gap: 2px; margin-top: 10px; height: 18px; }
.bar { flex: 1; border-radius: 2px; background: var(--accent); min-width: 2px; }
.bar.degraded { background: var(--warn); }
.bar.outage { background: var(--down); }
.meta-row { display: flex; justify-content: space-between; flex-wrap: wrap; gap: 8px; font-size: 12.5px; color: var(--muted); margin-top: 8px; }
.btn { display: inline-flex; align-items: center; justify-content: center; min-height: 40px; padding: 0 16px; border-radius: 10px; font-weight: 600; font-size: 14px; background: var(--accent); color: #000; border: 0; cursor: pointer; }
.btn.secondary { background: var(--raised); color: var(--text); border: 1px solid var(--border); }
pre, code { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-size: 12.5px; }
pre { background: var(--raised); border: 1px solid var(--border); border-radius: 10px; padding: 12px; overflow-x: auto; margin: 10px 0 0; }
.method { display: inline-block; font-size: 11px; font-weight: 700; padding: 2px 7px; border-radius: 6px; background: var(--raised); border: 1px solid var(--border); margin-right: 6px; }
.search-input { width: 100%; max-width: 360px; min-height: 40px; padding: 0 12px; border-radius: 10px; border: 1px solid var(--border); background: var(--card); color: var(--text); font-size: 14px; }
footer { border-top: 1px solid var(--border); padding: 18px 16px 32px; color: var(--muted); font-size: 12.5px; }
.footer-inner { max-width: 960px; margin: 0 auto; display: flex; flex-wrap: wrap; justify-content: space-between; gap: 10px; }
.footer-links { display: flex; flex-wrap: wrap; gap: 14px; }
@media (prefers-reduced-motion: reduce) { * { animation: none !important; transition: none !important; } }
@media print { header, footer, .btn { display: none; } body { background: #fff; color: #000; } }
`;

export function renderLayout(options: {
  title: string;
  description: string;
  active: NavKey;
  breadcrumbs: Array<{ label: string; href?: string }>;
  updatedAtIso: string;
  bodyHtml: string;
  autoRefreshSec?: number;
}): string {
  const navHtml = NAV_ITEMS.map((item) => {
    const current = item.key === options.active ? ' aria-current="page"' : '';
    return `<a href="${item.href}"${current}>${escapeHtml(item.label)}</a>`;
  }).join('');

  const crumbHtml = options.breadcrumbs
    .map((c, idx) => {
      const sep = idx > 0 ? '<span aria-hidden="true">/</span>' : '';
      return c.href
        ? `${sep}<a href="${escapeHtml(c.href)}">${escapeHtml(c.label)}</a>`
        : `${sep}<span>${escapeHtml(c.label)}</span>`;
    })
    .join('');

  const refreshMeta = options.autoRefreshSec
    ? `<meta http-equiv="refresh" content="${options.autoRefreshSec}">`
    : '';

  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <title>${escapeHtml(options.title)} · BeeTracker API</title>
  <meta name="description" content="${escapeHtml(options.description)}">
  <meta property="og:title" content="${escapeHtml(options.title)} · BeeTracker API">
  <meta property="og:description" content="${escapeHtml(options.description)}">
  <meta property="og:type" content="website">
  ${refreshMeta}
  <link rel="icon" type="image/svg+xml" href="data:image/svg+xml,${FAVICON_SVG}">
  <style>${SHARED_CSS}</style>
</head>
<body>
  <header>
    <div class="header-inner">
      <a class="brand" href="/status"><span class="brand-dot" aria-hidden="true"></span>BeeTracker API</a>
      <nav aria-label="Primary">${navHtml}</nav>
    </div>
  </header>
  <main class="wrap">
    <nav class="crumbs" aria-label="Breadcrumb">${crumbHtml}<span style="margin-left:auto" title="${escapeHtml(options.updatedAtIso)}">Updated <time class="num" datetime="${escapeHtml(options.updatedAtIso)}">${escapeHtml(options.updatedAtIso.replace('T', ' ').slice(0, 19))} UTC</time></span></nav>
    ${options.bodyHtml}
  </main>
  <footer>
    <div class="footer-inner">
      <span>BeeTracker API · Region bom1 · English</span>
      <div class="footer-links">
        <a href="/status">Status</a>
        <a href="/docs">Docs</a>
        <a href="/health">Health JSON</a>
        <a href="/openapi.yaml">OpenAPI</a>
        <a href="/incidents.xml">Incidents Feed</a>
        <a href="/sitemap.xml">Sitemap</a>
        <a href="/security.txt">Security</a>
      </div>
    </div>
  </footer>
</body>
</html>`;
}

export function htmlResponse(html: string, status = 200, maxAgeSec = 12): Response {
  return new Response(html, {
    status,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': `public, s-maxage=${maxAgeSec}, stale-while-revalidate=60`,
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY',
      'Referrer-Policy': 'no-referrer',
      'Strict-Transport-Security': 'max-age=63072000; includeSubDomains',
      'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; frame-ancestors 'none'",
    },
  });
}
