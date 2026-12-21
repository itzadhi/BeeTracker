import type { VercelRequest, VercelResponse } from '@vercel/node';

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (req.method !== 'GET') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  const supabaseUrl = process.env.SUPABASE_URL ?? '';
  const configured = Boolean(supabaseUrl && process.env.SUPABASE_ANON_KEY);

  return res.status(200).json({
    status: 'healthy',
    service: 'beetracker-api',
    runtime: 'nodejs',
    supabaseConfigured: configured,
    timestamp: new Date().toISOString(),
  });
}
