export const config = {
  runtime: 'edge',
};

export default function handler(req: Request): Response {
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    return Response.json({ error: 'Method not allowed' }, { status: 405 });
  }

  const supabaseUrl = process.env.SUPABASE_URL ?? '';
  const configured = Boolean(supabaseUrl && process.env.SUPABASE_ANON_KEY);

  return Response.json(
    {
      status: 'healthy',
      service: 'beetracker-api',
      runtime: 'edge',
      supabaseConfigured: configured,
      timestamp: new Date().toISOString(),
    },
    {
      status: 200,
      headers: { 'Cache-Control': 'no-store' },
    },
  );
}
