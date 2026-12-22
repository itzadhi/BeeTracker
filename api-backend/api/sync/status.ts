import type { VercelRequest, VercelResponse } from '@vercel/node';
import { createClient } from '@supabase/supabase-js';

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (req.method !== 'GET') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return res.status(401).json({ error: 'Unauthorized' });
  }

  const supabaseUrl = process.env.SUPABASE_URL ?? '';
  const anonKey = process.env.SUPABASE_ANON_KEY ?? '';
  if (!supabaseUrl || !anonKey) {
    return res.status(500).json({ error: 'Server configuration incomplete' });
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: authHeader } },
  });

  const { data: userData, error: userError } = await userClient.auth.getUser();
  if (userError || !userData.user) {
    return res.status(401).json({ error: 'Invalid token' });
  }

  const [{ count: ledgerCount }, { count: transactionCount }] = await Promise.all([
    userClient.from('ledgers').select('id', { count: 'exact', head: true }).eq('is_deleted', false),
    userClient.from('transactions').select('id', { count: 'exact', head: true }).eq('is_deleted', false),
  ]);

  return res.status(200).json({
    userId: userData.user.id,
    ledgers: ledgerCount ?? 0,
    transactions: transactionCount ?? 0,
    defaultCurrency: 'INR',
    checkedAt: new Date().toISOString(),
  });
}
