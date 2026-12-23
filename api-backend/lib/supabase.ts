import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { fetchWithTimeout } from './http.js';

let cachedAdminKey = '';
let cachedAdminClient: SupabaseClient | null = null;

/** Reuses the admin Supabase client across warm serverless invocations. */
export function getSharedAdminClient(
  supabaseUrl: string,
  serviceRoleKey: string,
  timeoutMs = 8_000,
): SupabaseClient {
  const cacheKey = `${supabaseUrl}::${serviceRoleKey.slice(0, 12)}`;
  if (cachedAdminClient && cachedAdminKey === cacheKey) {
    return cachedAdminClient;
  }
  cachedAdminKey = cacheKey;
  cachedAdminClient = createClient(supabaseUrl, serviceRoleKey, {
    global: {
      fetch: (input, init) =>
        fetchWithTimeout(
          typeof input === 'string' ? input : input.toString(),
          init ?? {},
          timeoutMs,
        ),
    },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  return cachedAdminClient;
}

export function createScopedUserClient(
  supabaseUrl: string,
  anonKey: string,
  jwtToken: string,
  timeoutMs = 5_000,
): SupabaseClient {
  return createClient(supabaseUrl, anonKey, {
    global: {
      headers: { Authorization: `Bearer ${jwtToken}` },
      fetch: (input, init) =>
        fetchWithTimeout(
          typeof input === 'string' ? input : input.toString(),
          init ?? {},
          timeoutMs,
        ),
    },
    auth: {
      persistSession: false,
      autoRefreshToken: false,
    },
  });
}
