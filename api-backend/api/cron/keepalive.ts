export const config = {
  runtime: 'edge',
};

const PING_TIMEOUT_MS = 4_000;

export default async function handler(req: Request): Promise<Response> {
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    return Response.json({ error: 'Method not allowed' }, { status: 405 });
  }

  const cronSecret = process.env.CRON_SECRET ?? '';
  if (cronSecret) {
    const authHeader = req.headers.get('authorization') ?? '';
    if (authHeader !== `Bearer ${cronSecret}`) {
      return Response.json({ error: 'Unauthorized' }, { status: 401 });
    }
  }

  const supabaseUrl = (process.env.SUPABASE_URL ?? '').replace(/\/+$/, '');
  const anonKey = process.env.SUPABASE_ANON_KEY ?? '';
  if (!supabaseUrl || !anonKey) {
    return Response.json(
      { ok: false, status: 'down', checkedAt: new Date().toISOString() },
      { status: 503, headers: { 'Cache-Control': 'no-store' } },
    );
  }

  const t0 = Date.now();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), PING_TIMEOUT_MS);

  try {
    const headers = { apikey: anonKey };
    const [dbRes, authRes] = await Promise.all([
      fetch(`${supabaseUrl}/rest/v1/profiles?select=id&limit=1`, {
        method: 'GET',
        headers,
        signal: controller.signal,
      }),
      fetch(`${supabaseUrl}/auth/v1/health`, {
        method: 'GET',
        headers,
        signal: controller.signal,
      }),
    ]);

    const ok = dbRes.status < 500 && authRes.status < 500;
    return Response.json(
      {
        ok,
        status: ok ? 'operational' : 'degraded',
        latencyMs: Date.now() - t0,
        checkedAt: new Date().toISOString(),
      },
      {
        status: ok ? 200 : 503,
        headers: { 'Cache-Control': 'no-store' },
      },
    );
  } catch {
    return Response.json(
      {
        ok: false,
        status: 'down',
        latencyMs: Date.now() - t0,
        checkedAt: new Date().toISOString(),
      },
      { status: 503, headers: { 'Cache-Control': 'no-store' } },
    );
  } finally {
    clearTimeout(timer);
  }
}
