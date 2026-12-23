import {
  API_VERSION,
  edgeError,
  edgeJson,
  edgeMethodNotAllowed,
  edgeOptions,
  legacyDeprecationHeaders,
  newRequestId,
  readApiEnv,
} from '../lib/http';

export const config = {
  runtime: 'edge',
};

export default function handler(req: Request): Response {
  if (req.method === 'OPTIONS') {
    return edgeOptions('GET, OPTIONS');
  }
  if (req.method !== 'GET') {
    return edgeMethodNotAllowed('GET, OPTIONS');
  }

  const reqId = newRequestId();
  const depHeaders = legacyDeprecationHeaders(new URL(req.url).pathname);

  try {
    const env = readApiEnv();
    if (!env) {
      return edgeError(
        'CONFIG_MISSING',
        'Server configuration missing.',
        503,
        depHeaders,
        reqId,
      );
    }

    return edgeJson(
      {
        supabaseUrl: env.SUPABASE_URL,
        supabaseAnonKey: env.SUPABASE_ANON_KEY,
        storageBucket: env.SUPABASE_STORAGE_BUCKET,
        defaultCurrency: 'INR',
        apiVersion: API_VERSION,
      },
      200,
      {
        ...depHeaders,
        'Cache-Control': 'public, max-age=300, s-maxage=300',
      },
      reqId,
    );
  } catch {
    return edgeError(
      'INTERNAL_ERROR',
      'Internal server error.',
      500,
      depHeaders,
      reqId,
    );
  }
}
