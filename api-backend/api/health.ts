export const config = {
  runtime: 'edge',
};

const STARTED_AT = Date.now();
const APP_VERSION = '1.0.0';

export default function handler(req: Request): Response {
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    return Response.json({ error: 'Method not allowed' }, { status: 405 });
  }

  const uptimeSeconds = Math.max(0, Math.floor((Date.now() - STARTED_AT) / 1000));

  return Response.json(
    {
      status: 'ok',
      uptime: uptimeSeconds,
      version: APP_VERSION,
      time: new Date().toISOString(),
    },
    {
      status: 200,
      headers: { 'Cache-Control': 'no-store' },
    },
  );
}
