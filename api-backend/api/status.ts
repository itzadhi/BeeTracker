import {
  BASE_SECURITY_HEADERS,
  edgeJson,
  edgeMethodNotAllowed,
  edgeOptions,
} from '../lib/http';

export const config = {
  runtime: 'edge',
};

type ServiceState = 'operational' | 'degraded' | 'down';

interface DependencyCheck {
  name: string;
  status: ServiceState;
  latencyMs: number;
}

interface StatusPayload {
  overall: ServiceState;
  banner: string;
  uptimeSeconds: number;
  version: string;
  checkedAt: string;
  cached: boolean;
  dependencies: DependencyCheck[];
}

const STARTED_AT = Date.now();
const APP_VERSION = '1.0.0';
const CACHE_TTL_MS = 12_000;
const CHECK_TIMEOUT_MS = 2_500;
const DEGRADED_THRESHOLD_MS = 1_200;
const RATE_LIMIT_WINDOW_MS = 60_000;
const RATE_LIMIT_MAX_REQUESTS = 30;

let cachedResult: { expiresAt: number; payload: StatusPayload } | null = null;
const rateBuckets = new Map<string, { count: number; resetAt: number }>();

function getClientKey(req: Request): string {
  const fwd = req.headers.get('x-forwarded-for');
  if (fwd) return fwd.split(',')[0].trim();
  return req.headers.get('x-real-ip') ?? 'unknown';
}

function isRateLimited(clientKey: string): { limited: boolean; retryAfterSec: number } {
  const now = Date.now();
  const bucket = rateBuckets.get(clientKey);
  if (!bucket || now >= bucket.resetAt) {
    rateBuckets.set(clientKey, { count: 1, resetAt: now + RATE_LIMIT_WINDOW_MS });
    if (rateBuckets.size > 500) {
      for (const [k, v] of rateBuckets.entries()) {
        if (now >= v.resetAt) rateBuckets.delete(k);
      }
    }
    return { limited: false, retryAfterSec: 0 };
  }
  bucket.count += 1;
  if (bucket.count > RATE_LIMIT_MAX_REQUESTS) {
    return {
      limited: true,
      retryAfterSec: Math.max(1, Math.ceil((bucket.resetAt - now) / 1000)),
    };
  }
  return { limited: false, retryAfterSec: 0 };
}

async function pingDependency(
  name: string,
  url: string,
  headers: Record<string, string>,
): Promise<DependencyCheck> {
  const t0 = Date.now();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), CHECK_TIMEOUT_MS);
  try {
    const res = await fetch(url, {
      method: 'GET',
      headers,
      signal: controller.signal,
    });
    const latencyMs = Date.now() - t0;
    if (res.status >= 500) {
      return { name, status: 'down', latencyMs };
    }
    if (latencyMs > DEGRADED_THRESHOLD_MS) {
      return { name, status: 'degraded', latencyMs };
    }
    return { name, status: 'operational', latencyMs };
  } catch {
    return { name, status: 'down', latencyMs: Date.now() - t0 };
  } finally {
    clearTimeout(timer);
  }
}

async function runChecks(): Promise<StatusPayload> {
  const now = Date.now();
  if (cachedResult && now < cachedResult.expiresAt) {
    return {
      ...cachedResult.payload,
      uptimeSeconds: Math.max(0, Math.floor((now - STARTED_AT) / 1000)),
      cached: true,
    };
  }

  const supabaseUrl = (process.env.SUPABASE_URL ?? '').replace(/\/+$/, '');
  const anonKey = process.env.SUPABASE_ANON_KEY ?? '';

  const apiStart = Date.now();
  let deps: DependencyCheck[];

  if (!supabaseUrl || !anonKey) {
    deps = [
      { name: 'API', status: 'operational', latencyMs: Math.max(1, Date.now() - apiStart) },
      { name: 'Database', status: 'down', latencyMs: 0 },
      { name: 'Auth', status: 'down', latencyMs: 0 },
      { name: 'Storage', status: 'down', latencyMs: 0 },
    ];
  } else {
    const commonHeaders = { apikey: anonKey };
    const [dbCheck, authCheck, storageCheck] = await Promise.all([
      pingDependency('Database', `${supabaseUrl}/rest/v1/profiles?select=id&limit=1`, commonHeaders),
      pingDependency('Auth', `${supabaseUrl}/auth/v1/health`, commonHeaders),
      pingDependency('Storage', `${supabaseUrl}/storage/v1/healthcheck`, commonHeaders),
    ]);
    deps = [
      { name: 'API', status: 'operational', latencyMs: Math.max(1, Date.now() - apiStart) },
      dbCheck,
      authCheck,
      storageCheck,
    ];
  }

  const hasDown = deps.some((d) => d.status === 'down');
  const hasDegraded = deps.some((d) => d.status === 'degraded');
  const overall: ServiceState = hasDown
    ? 'down'
    : hasDegraded
      ? 'degraded'
      : 'operational';
  const banner =
    overall === 'operational'
      ? 'All systems operational'
      : overall === 'degraded'
        ? 'Degraded'
        : 'Down';

  const payload: StatusPayload = {
    overall,
    banner,
    uptimeSeconds: Math.max(0, Math.floor((Date.now() - STARTED_AT) / 1000)),
    version: APP_VERSION,
    checkedAt: new Date().toISOString(),
    cached: false,
    dependencies: deps,
  };

  cachedResult = { expiresAt: Date.now() + CACHE_TTL_MS, payload };
  return payload;
}

function renderHtml(initial: StatusPayload): string {
  const initialJson = JSON.stringify(initial).replace(/</g, '\\u003c');
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>BeeTracker Status</title>
  <link rel="preconnect" href="https://fonts.googleapis.com" />
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
  <link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans:wght@400;500;600;700&display=swap" rel="stylesheet" />
  <style>
    :root {
      --bg: #0B0B0B;
      --card: #161616;
      --raised: #1C1C1C;
      --border: #242424;
      --text: #FFFFFF;
      --muted: #8A8A8A;
      --green: #3DDC3D;
      --yellow: #F59E0B;
      --red: #EF4444;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      background: var(--bg);
      color: var(--text);
      font-family: "IBM Plex Sans", -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      min-height: 100vh;
      padding: 24px 16px 40px;
    }
    .wrap { max-width: 680px; margin: 0 auto; }
    .header {
      display: flex;
      align-items: center;
      justify-content: space-between;
      margin-bottom: 20px;
      gap: 12px;
    }
    .brand { font-size: 20px; font-weight: 600; letter-spacing: -0.3px; }
    .refresh-pill {
      font-size: 12px;
      color: var(--muted);
      background: var(--card);
      border: 1px solid var(--border);
      padding: 6px 12px;
      border-radius: 999px;
    }
    .banner {
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 20px;
      padding: 22px 20px;
      display: flex;
      align-items: center;
      gap: 14px;
      margin-bottom: 16px;
    }
    .banner-dot {
      width: 14px;
      height: 14px;
      border-radius: 50%;
      flex-shrink: 0;
    }
    .banner-title { font-size: 20px; font-weight: 600; margin: 0; }
    .banner-sub { font-size: 13px; color: var(--muted); margin-top: 4px; }
    .card {
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 16px;
      overflow: hidden;
      margin-bottom: 16px;
    }
    .row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding: 16px 18px;
      border-bottom: 1px solid var(--border);
    }
    .row:last-child { border-bottom: none; }
    .row-left { display: flex; align-items: center; gap: 12px; }
    .dot { width: 10px; height: 10px; border-radius: 50%; flex-shrink: 0; }
    .dot-operational { background: var(--green); box-shadow: 0 0 8px rgba(61, 220, 61, 0.55); }
    .dot-degraded { background: var(--yellow); box-shadow: 0 0 8px rgba(245, 158, 11, 0.55); }
    .dot-down { background: var(--red); box-shadow: 0 0 8px rgba(239, 68, 68, 0.55); }
    .name { font-size: 15px; font-weight: 500; }
    .row-right { display: flex; align-items: center; gap: 12px; font-size: 13px; color: var(--muted); }
    .state-label { font-weight: 500; text-transform: capitalize; }
    .state-operational { color: var(--green); }
    .state-degraded { color: var(--yellow); }
    .state-down { color: var(--red); }
    .meta-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(170px, 1fr));
      gap: 10px;
      margin-bottom: 16px;
    }
    .meta-box {
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 14px;
      padding: 14px 16px;
    }
    .meta-label { font-size: 12px; color: var(--muted); margin-bottom: 6px; }
    .meta-val { font-size: 15px; font-weight: 600; }
    .note {
      font-size: 12px;
      color: var(--muted);
      line-height: 1.5;
      padding: 0 4px;
    }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="header">
      <div class="brand">BeeTracker System Status</div>
      <div class="refresh-pill" id="refreshLabel">Auto-refreshes every 30s</div>
    </div>

    <div class="banner">
      <span class="banner-dot dot-${initial.overall}" id="bannerDot"></span>
      <div>
        <div class="banner-title" id="bannerTitle">${initial.banner}</div>
        <div class="banner-sub" id="bannerSub">Live health of BeeTracker backend services</div>
      </div>
    </div>

    <div class="card" id="depsList"></div>

    <div class="meta-grid">
      <div class="meta-box">
        <div class="meta-label">Instance Uptime</div>
        <div class="meta-val" id="uptimeVal">-</div>
      </div>
      <div class="meta-box">
        <div class="meta-label">App Version</div>
        <div class="meta-val" id="versionVal">-</div>
      </div>
      <div class="meta-box">
        <div class="meta-label">Last Checked</div>
        <div class="meta-val" id="checkedVal">-</div>
      </div>
    </div>

    <div class="note">
      Hosted on Vercel serverless/edge runtime. Idle instances may experience a brief cold start on first request after inactivity; checks are cached for 12 seconds.
    </div>
  </div>

  <script>
    (function () {
      var data = ${initialJson};
      function formatUptime(sec) {
        if (sec < 60) return sec + 's';
        var m = Math.floor(sec / 60);
        if (m < 60) return m + 'm ' + (sec % 60) + 's';
        var h = Math.floor(m / 60);
        return h + 'h ' + (m % 60) + 'm';
      }
      function labelFor(state) {
        if (state === 'operational') return 'Operational';
        if (state === 'degraded') return 'Degraded';
        return 'Down';
      }
      function render(d) {
        document.getElementById('bannerDot').className = 'banner-dot dot-' + d.overall;
        document.getElementById('bannerTitle').textContent = d.banner;
        document.getElementById('uptimeVal').textContent = formatUptime(d.uptimeSeconds);
        document.getElementById('versionVal').textContent = 'v' + d.version;
        document.getElementById('checkedVal').textContent = new Date(d.checkedAt).toLocaleTimeString();
        var list = document.getElementById('depsList');
        list.innerHTML = d.dependencies.map(function (dep) {
          return '<div class="row">' +
            '<div class="row-left"><span class="dot dot-' + dep.status + '"></span><span class="name">' + dep.name + '</span></div>' +
            '<div class="row-right"><span class="state-label state-' + dep.status + '">' + labelFor(dep.status) + '</span><span>' + dep.latencyMs + ' ms</span></div>' +
          '</div>';
        }).join('');
      }
      render(data);
      setInterval(function () {
        fetch('/status?format=json', { cache: 'no-store' })
          .then(function (r) { return r.ok ? r.json() : null; })
          .then(function (next) { if (next) render(next); })
          .catch(function () {});
      }, 30000);
    })();
  </script>
</body>
</html>`;
}

export default async function handler(req: Request): Promise<Response> {
  if (req.method === 'OPTIONS') {
    return edgeOptions('GET, HEAD, OPTIONS');
  }
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    return edgeMethodNotAllowed('GET, HEAD, OPTIONS');
  }

  try {
    const rl = isRateLimited(getClientKey(req));
    if (rl.limited) {
      return edgeJson(
        { error: 'Too many requests' },
        429,
        {
          'Retry-After': String(rl.retryAfterSec),
          'Cache-Control': 'no-store',
        },
      );
    }

    const payload = await runChecks();
    const url = new URL(req.url);
    if (url.searchParams.get('format') === 'json') {
      return edgeJson(
        payload,
        payload.overall === 'down' ? 503 : 200,
        { 'Cache-Control': 'no-store' },
      );
    }

    return new Response(renderHtml(payload), {
      status: payload.overall === 'down' ? 503 : 200,
      headers: {
        ...BASE_SECURITY_HEADERS,
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-store',
      },
    });
  } catch {
    return edgeJson({ error: 'Internal server error' }, 500, {
      'Cache-Control': 'no-store',
    });
  }
}
