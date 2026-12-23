import type { VercelRequest, VercelResponse } from '@vercel/node';
import { z } from 'zod';
import {
  applyNodeCors,
  handleNodePreflight,
  isAbortOrTimeoutError,
  newRequestId,
  nodeError,
  nodeJson,
  nodeMethodNotAllowed,
  readApiEnv,
} from '../../lib/http.js';
import { createScopedUserClient } from '../../lib/supabase.js';

const querySchema = z.object({
  limit: z.coerce.number().int().min(1).max(100).default(50),
  offset: z.coerce.number().int().min(0).default(0),
});

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (handleNodePreflight(req, res, 'GET, OPTIONS')) {
    return;
  }
  if (req.method !== 'GET') {
    return nodeMethodNotAllowed(res, 'GET, OPTIONS');
  }

  const reqId = newRequestId();
  applyNodeCors(res, 'GET, OPTIONS', reqId, req.url ?? '');

  const env = readApiEnv();
  if (!env) {
    return nodeError(
      res,
      503,
      'CONFIG_MISSING',
      'Server configuration missing.',
      reqId,
    );
  }

  const parsedQuery = querySchema.safeParse(req.query ?? {});
  if (!parsedQuery.success) {
    return nodeError(
      res,
      400,
      'VALIDATION_ERROR',
      'Invalid pagination parameters (limit 1..100, offset >= 0).',
      reqId,
    );
  }

  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return nodeError(
      res,
      401,
      'UNAUTHORIZED',
      'Missing Authorization header.',
      reqId,
    );
  }

  const token = authHeader.slice('Bearer '.length).trim();
  if (token.length < 16) {
    return nodeError(res, 401, 'UNAUTHORIZED', 'Invalid access token.', reqId);
  }

  try {
    const userClient = createScopedUserClient(
      env.SUPABASE_URL,
      env.SUPABASE_ANON_KEY,
      token,
      5_000,
    );

    const { data: userData, error: userError } = await userClient.auth.getUser();
    if (userError || !userData.user) {
      return nodeError(
        res,
        401,
        'UNAUTHORIZED',
        'Invalid or expired access token.',
        reqId,
      );
    }

    const { limit, offset } = parsedQuery.data;
    const [ledgersResult, transactionsResult] = await Promise.all([
      userClient
        .from('ledgers')
        .select('id, name, updated_at', { count: 'exact' })
        .eq('owner_id', userData.user.id)
        .eq('is_deleted', false)
        .order('updated_at', { ascending: false })
        .range(offset, offset + limit - 1),
      userClient
        .from('transactions')
        .select('id', { count: 'exact', head: true })
        .eq('user_id', userData.user.id)
        .eq('is_deleted', false),
    ]);

    if (ledgersResult.error || transactionsResult.error) {
      return nodeError(
        res,
        503,
        'UPSTREAM_UNAVAILABLE',
        'Database temporarily unavailable.',
        reqId,
      );
    }

    return nodeJson(
      res,
      200,
      {
        userId: userData.user.id,
        ledgersCount: ledgersResult.count ?? 0,
        transactionsCount: transactionsResult.count ?? 0,
        ledgers: ledgersResult.data ?? [],
        pagination: { limit, offset },
        checkedAt: new Date().toISOString(),
        requestId: reqId,
      },
      reqId,
    );
  } catch (error) {
    if (isAbortOrTimeoutError(error)) {
      return nodeError(
        res,
        504,
        'UPSTREAM_TIMEOUT',
        'Upstream request timed out.',
        reqId,
      );
    }
    return nodeError(res, 500, 'INTERNAL_ERROR', 'Internal server error.', reqId);
  }
}
