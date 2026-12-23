import type { VercelRequest, VercelResponse } from '@vercel/node';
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
import { createScopedUserClient, getSharedAdminClient } from '../../lib/supabase.js';

const STORAGE_LIST_LIMIT = 1000;

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (handleNodePreflight(req, res, 'POST, DELETE, OPTIONS')) {
    return;
  }
  if (req.method !== 'POST' && req.method !== 'DELETE') {
    return nodeMethodNotAllowed(res, 'POST, DELETE, OPTIONS');
  }

  const reqId = newRequestId();
  applyNodeCors(res, 'POST, DELETE, OPTIONS', reqId, req.url ?? '');

  const env = readApiEnv();
  if (!env || !env.SUPABASE_SERVICE_ROLE_KEY) {
    return nodeError(
      res,
      503,
      'CONFIG_MISSING',
      'Server configuration missing.',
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
      8_000,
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

    const userId = userData.user.id;
    const adminClient = getSharedAdminClient(
      env.SUPABASE_URL,
      env.SUPABASE_SERVICE_ROLE_KEY,
      8_000,
    );

    let offset = 0;
    while (true) {
      const { data: files, error: listError } = await adminClient.storage
        .from(env.SUPABASE_STORAGE_BUCKET)
        .list(`users/${userId}`, { limit: STORAGE_LIST_LIMIT, offset });

      if (listError) {
        const message = listError.message.toLowerCase();
        const isNotFound =
          message.includes('not found') || message.includes('does not exist');
        if (!isNotFound) {
          return nodeError(
            res,
            502,
            'STORAGE_CLEANUP_FAILED',
            'Failed to clean up user storage before account deletion.',
            reqId,
          );
        }
        break;
      }

      if (!files || files.length === 0) break;

      const paths = files
        .filter((f) => f.name && !f.name.endsWith('/'))
        .map((f) => `users/${userId}/${f.name}`);

      if (paths.length > 0) {
        const { error: removeError } = await adminClient.storage
          .from(env.SUPABASE_STORAGE_BUCKET)
          .remove(paths);
        if (removeError) {
          return nodeError(
            res,
            502,
            'STORAGE_DELETE_FAILED',
            'Failed to delete user storage objects.',
            reqId,
          );
        }
      }

      if (files.length < STORAGE_LIST_LIMIT) break;
      offset += files.length;
    }

    const { error: deleteError } = await adminClient.auth.admin.deleteUser(userId);
    if (deleteError) {
      return nodeError(
        res,
        502,
        'USER_DELETE_FAILED',
        'Failed to delete user account.',
        reqId,
      );
    }

    return nodeJson(res, 200, { deleted: true, userId, requestId: reqId }, reqId);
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
