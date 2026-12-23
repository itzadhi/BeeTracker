import type { VercelRequest, VercelResponse } from '@vercel/node';
import { createClient } from '@supabase/supabase-js';
import {
  fetchWithTimeout,
  handleNodePreflight,
  isAbortOrTimeoutError,
  nodeJson,
  nodeMethodNotAllowed,
} from '../../lib/http';

const UPSTREAM_TIMEOUT_MS = 8_000;
const STORAGE_LIST_LIMIT = 1000;

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (handleNodePreflight(req, res, 'POST, DELETE, OPTIONS')) {
    return;
  }
  if (req.method !== 'POST' && req.method !== 'DELETE') {
    return nodeMethodNotAllowed(res, 'POST, DELETE, OPTIONS');
  }

  const supabaseUrl = process.env.SUPABASE_URL?.trim();
  const supabaseAnonKey = process.env.SUPABASE_ANON_KEY?.trim();
  const supabaseServiceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  const storageBucket =
    process.env.SUPABASE_STORAGE_BUCKET?.trim() || 'beetracker-backups';

  if (!supabaseUrl || !supabaseAnonKey || !supabaseServiceRoleKey) {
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
    const timedFetch: typeof fetch = (input, init) =>
      fetchWithTimeout(
        typeof input === 'string' ? input : input.toString(),
        init ?? {},
        UPSTREAM_TIMEOUT_MS,
      );

    const userClient = createClient(supabaseUrl, supabaseAnonKey, {
      global: {
        headers: { Authorization: `Bearer ${token}` },
        fetch: timedFetch,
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

    const userId = userData.user.id;

    const adminClient = createClient(supabaseUrl, supabaseServiceRoleKey, {
      global: { fetch: timedFetch },
      auth: { persistSession: false, autoRefreshToken: false },
    });

    // Clean up user storage files in batches so accounts with >1000 objects don't leave orphans.
    let offset = 0;
    while (true) {
      const { data: files, error: listError } = await adminClient.storage
        .from(storageBucket)
        .list(`users/${userId}`, { limit: STORAGE_LIST_LIMIT, offset });

      if (listError) {
        const message = listError.message.toLowerCase();
        const isNotFound =
          message.includes('not found') || message.includes('does not exist');
        if (!isNotFound) {
          return nodeJson(res, 502, {
            error: 'Failed to clean up user storage before account deletion',
          });
        }
        break;
      }

      if (!files || files.length === 0) {
        break;
      }

      const paths = files
        .filter((f) => f.name && !f.name.endsWith('/'))
        .map((f) => `users/${userId}/${f.name}`);

      if (paths.length > 0) {
        const { error: removeError } = await adminClient.storage
          .from(storageBucket)
          .remove(paths);
        if (removeError) {
          return nodeJson(res, 502, {
            error: 'Failed to delete user storage objects',
          });
        }
      }

      if (files.length < STORAGE_LIST_LIMIT) {
        break;
      }
      offset += files.length;
    }

    const { error: deleteError } = await adminClient.auth.admin.deleteUser(userId);
    if (deleteError) {
      return nodeJson(res, 502, { error: 'Failed to delete user account' });
    }

    return nodeJson(res, 200, { deleted: true, userId });
  } catch (error) {
    if (isAbortOrTimeoutError(error)) {
      return nodeJson(res, 504, { error: 'Upstream request timed out' });
    }
    return nodeJson(res, 500, { error: 'Internal server error' });
  }
}
