import {
  edgeJson,
  edgeMethodNotAllowed,
  edgeOptions,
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

  try {
    return edgeJson(
      {
        service: 'beetracker-api',
        status: 'ok',
        version: '1.0.0',
        runtime: 'edge',
        defaultCurrency: 'INR',
        endpoints: [
          '/health',
          '/status',
          '/api/health',
          '/api/status',
          '/api/config',
          '/api/sync/status',
          '/api/auth/delete-account',
          '/api/cron/keepalive',
        ],
      },
      200,
      { 'Cache-Control': 'public, max-age=60, s-maxage=60' },
    );
  } catch {
    return edgeJson({ error: 'Internal server error' }, 500);
  }
}
