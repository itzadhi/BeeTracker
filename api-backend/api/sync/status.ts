import type { VercelRequest, VercelResponse } from '@vercel/node';
import { createClient } from '@supabase/supabase-js';
import {
  fetchWithTimeout,
  handleNodePreflight,
  isAbortOrTimeoutError,
  nodeJson,
  nodeMethodNotAllowed,
} from '../../lib/http';

const UPSTREAM_TIMEOUT_MS = 5_000;

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (handleNodePreflight(req, res, 'GET, OPTIONS')) {
    return;
  }
  if (req.method !== 'GET') {
    return nodeMethodNotAllowed(res, 'GET, OPTIONS');
  }

  const supabaseUrl = process.env.SUPABASE_URL?.trim();
  const supabaseAnonKey = process.env.SUPABASE_ANON_KEY?.trim();
  if (!supabaseUrl || !supabaseAnonKey) {
    return nodeJson(res, 503, { error: 'Server configuration missing' });
  }

  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return nodeJson(res, 401, { error: 'Missing Authorization header' });
  }

  const token = authHeader.slice('Bearer '.length).trim();
  if (token.length < 16) {
    return nodeJson(res, 401, { error: 'Invalid access token' });
  }

  try {
    const userClient = createClient(supabaseUrl, supabaseAnonKey, {
      global: {
        headers: { Authorization: `Bearer ${token}` },
        fetch: (input, init) =>
          fetchWithTimeout(
            typeof input === 'string' ? input : input.toString(),
            init ?? {},
            UPSTREAM_TIMEOUT_MS,
          ),
      },
      auth: {
        persistSession: false,
        autoRefreshToken: false,
      },
    });

    const { data: userData, error: userError } = await userClient.auth.getUser();
    if (userError || !userData.user) {
      return nodeJson(res, 401, { error: 'Invalid or expired access token' });
    }

    const [ledgersResult, transactionsResult] = await Promise.all([
      userClient
        .from('ledgers')
        .select('id', { count: 'exact', head: true })
        .eq('user_id', userData.user.id),
      userClient
        .from('transactions')
        .select('id', { count: 'exact', head: true })
        .eq('user_id', userData.user.id),
    ]);

    if (ledgersResult.error || transactionsResult.error) {
      return nodeJson(res, 503, { error: 'Database temporarily unavailable' });
    }

    return nodeJson(res, 200, {
      userId: userData.user.id,
      ledgersCount: ledgersResult.count ?? 0,
      transactionsCount: transactionsResult.count ?? 0,
      checkedAt: new Date().toISOString(),
    });
  } catch (error) {
    if (isAbortOrTimeoutError(error)) {
      return nodeJson(res, 504, { error: 'Upstream request timed out' });
    }
    return nodeJson(res, 500, { error: 'Internal server error' });
  }
}
