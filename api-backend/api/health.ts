import {
  edgeJson,
  edgeMethodNotAllowed,
  edgeOptions,
} from '../lib/http';

export const config = {
  runtime: 'edge',
};

const STARTED_AT_MS = Date.now();

export default function handler(req: Request): Response {
  if (req.method === 'OPTIONS') {
    return edgeOptions('GET, OPTIONS');
  }
  if (req.method !== 'GET') {
    return edgeMethodNotAllowed('GET, OPTIONS');
  }

  try {
    const now = new Date();
    const uptimeSeconds = Math.max(0, Math.floor((now.getTime() - STARTED_AT_MS) / 1000));

    return edgeJson(
      {
        status: 'ok',
        uptime: uptimeSeconds,
        version: '1.0.0',
        time: now.toISOString(),
      },
      200,
      { 'Cache-Control': 'no-store' },
    );
  } catch {
    return edgeJson({ status: 'error', error: 'Internal server error' }, 500);
  }
}
